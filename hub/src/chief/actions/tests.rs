use super::*;
use crate::chief::{Settings, tests::{Temp, at, picture}};
use std::sync::mpsc;

fn stage(chief: &Chief, id: &str, kind: &str) {
    chief.change(|state| {
        state.suggestions.push(serde_json::from_value(json!({
            "id":id, "project":"example/catalog", "kind":kind, "title":"Check report",
            "reason":"The report is ready", "text":"Review the report now.",
            "session":if kind == "message" { json!({"environment":"machine","thread":"session"}) } else { Value::Null },
            "status":"waiting", "decidedAt":0, "decisionReason":""
        })).unwrap());
        Ok(())
    }).unwrap();
}

#[test]
fn double_taps_send_only_once_and_preserve_the_edited_text_exactly() {
    let dir = Temp::new();
    let chief = dir.chief(Settings::default());
    stage(&chief, "message", "message");
    let pic = picture();
    let date = at("2026-02-16T09:00:00Z[UTC]");
    let original = Action { request: "first".into(), id: "message".into(), action: "approve".into(),
        text: Some("  First line\nSecond line\n".into()), ..Default::default() };
    let other_tap = Action { request: "second".into(), id: "message".into(), action: "approve".into(), ..Default::default() };
    std::thread::scope(|scope| {
        let (begin, sending) = mpsc::channel();
        let (finish, wait) = mpsc::channel();
        let one = &chief;
        let p = &pic;
        let t = &date;
        let owner = &original;
        let worker = scope.spawn(move || one.decide(owner, p, t, |session, text, id| {
            assert_eq!(session.thread, "session");
            assert_eq!(text, "  First line\nSecond line\n");
            assert_eq!(id, "chief-message");
            begin.send(()).unwrap();
            wait.recv().unwrap();
            Ok(())
        }, |_, _, _| unreachable!()));
        sending.recv().unwrap();
        let two = Chief::new(dir.path().into());
        assert_eq!(two.decide(&other_tap, p, t, |_, _, _| panic!("sent twice"), |_, _, _| unreachable!()).unwrap()["status"], "mayHaveBeenSent");
        finish.send(()).unwrap();
        assert_eq!(worker.join().unwrap().unwrap()["status"], "approved");
    });
    let restarted = Chief::new(dir.path().into());
    assert_eq!(restarted.decide(&original, &pic, &date, |_, _, _| panic!("sent twice"), |_, _, _| unreachable!()).unwrap()["status"], "approved");
    let diary = chief.brain_list("diary/2026-02-16", &pic).unwrap();
    assert_eq!(diary["entries"].as_array().unwrap().len(), 1);
}

#[test]
fn lost_send_reply_can_never_retry_even_with_a_fresh_request_id() {
    let dir = Temp::new();
    let chief = dir.chief(Settings::default());
    stage(&chief, "message", "message");
    let pic = picture();
    let now = at("2026-02-16T09:00:00Z[UTC]");
    let mut approve = Action { request: "lost".into(), id: "message".into(), action: "approve".into(), ..Default::default() };
    let reply = chief.decide(&approve, &pic, &now, |_, _, _| Err(Delivery::Uncertain), |_, _, _| unreachable!()).unwrap();
    assert_eq!(reply["status"], "mayHaveBeenSent");
    approve.request = "retry".into();
    let chief = Chief::new(dir.path().into());
    let again = chief.decide(&approve, &pic, &now, |_, _, _| panic!("sent twice"), |_, _, _| unreachable!()).unwrap();
    assert_eq!(again["status"], "mayHaveBeenSent");
}

#[test]
fn approvals_recheck_session_and_only_notes_kept_by_the_owner_enter_the_brain() {
    let dir = Temp::new();
    let chief = dir.chief(Settings::default());
    stage(&chief, "message", "message");
    let mut pic = picture();
    pic.projects[0].sessions.clear();
    let date = at("2026-02-16T09:00:00Z[UTC]");
    let approve = Action { request: "stale".into(), id: "message".into(), action: "approve".into(), ..Default::default() };
    assert_eq!(chief.decide(&approve, &pic, &date, |_, _, _| panic!("sent to stale session"), |_, _, _| unreachable!()).unwrap()["status"], "waiting");
    let note = serde_json::from_value(json!({"id": "one-note", "scope":"you", "kind":"preference",
        "text":"Keep reports short.", "from":"A local transcript"})).unwrap();
    chief.change(|s| { s.notes.push(note); Ok(()) }).unwrap();
    assert!(brain::entries(dir.path(), "you").unwrap().is_empty());
    let edit = Action { request: "edit-note".into(), id: "one-note".into(), action: "edit".into(),
        text: Some("Keep release reports short.".into()), until: Some("2027-01-01".into()), ..Default::default() };
    chief.review_note(&edit, &pic).unwrap();
    assert!(brain::entries(dir.path(), "you").unwrap().is_empty());
    let keep = Action { request: "keep-note".into(), id: "one-note".into(), action: "keep".into(), ..Default::default() };
    chief.review_note(&keep, &pic).unwrap();
    chief.review_note(&keep, &pic).unwrap();
    let entries = brain::entries(dir.path(), "you").unwrap();
    assert_eq!(entries.len(), 1);
    assert_eq!((&*entries[0].text, &*entries[0].until), ("Keep release reports short.", "2027-01-01"));
}

#[test]
fn different_request_ids_cannot_repeat_a_decided_idea() {
    let dir = Temp::new();
    let chief = dir.chief(Settings::default());
    stage(&chief, "idea", "idea");
    let pic = picture();
    let date = at("2026-02-16T09:00:00Z[UTC]");
    let mut action = Action { request: "first".into(), id: "idea".into(), action: "approve".into(), ..Default::default() };
    assert_eq!(chief.decide(&action, &pic, &date, |_, _, _| unreachable!(), |project, title, id| {
        assert_eq!((project, title, id), ("example/catalog", "Check report", "chief-idea"));
        Ok(())
    }).unwrap()["status"], "approved");
    action.request = "another".into();
    assert_eq!(chief.decide(&action, &pic, &date, |_, _, _| unreachable!(), |_, _, _| panic!("task added twice")).unwrap()["status"], "approved");
}

#[test]
fn a_certain_send_failure_leaves_the_suggestion_waiting_for_a_fresh_approval() {
    let dir = Temp::new();
    let chief = dir.chief(Settings::default());
    stage(&chief, "message", "message");
    let now = at("2026-02-16T09:00:00Z[UTC]");
    let mut action = Action { request: "first".into(), id: "message".into(), action: "approve".into(), ..Default::default() };
    let pic = picture();
    let reply = chief.decide(&action, &pic, &now, |_, _, _| Err(Delivery::NotSent("Session gone".into())), |_, _, _| unreachable!()).unwrap();
    assert_eq!(reply, json!({"status":"waiting","reason":"Session gone"}));
    assert_eq!(chief.decide(&action, &pic, &now, |_, _, _| panic!("same request replayed"), |_, _, _| unreachable!()).unwrap(), reply);
    action.request = "new-approval".into();
    assert_eq!(chief.decide(&action, &pic, &now, |_, _, _| Ok(()), |_, _, _| unreachable!()).unwrap()["status"], "approved");
}
