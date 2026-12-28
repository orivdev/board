use super::*;
use crate::chief::{Settings, tests::{Temp, at, picture}};
use std::sync::mpsc;

fn stage(chief: &Chief, id: &str, kind: &str) -> String {
    chief.change(|state| {
        state.suggestions.push(serde_json::from_value(json!({
            "id":id, "project":"example/catalog", "kind":kind, "title":"Check report",
            "reason":"The report is ready", "text":"Review the report now.",
            "session":if kind == "message" { json!({"environment":"machine","thread":"session"}) } else { Value::Null },
            "status":"waiting", "decidedAt":0, "decisionReason":""
        })).unwrap());
        Ok(())
    }).unwrap();
    chief.state().unwrap().suggestions.last().unwrap().revision()
}

#[test]
fn double_taps_send_only_once_and_preserve_the_edited_text_exactly() {
    let dir = Temp::new();
    let chief = dir.chief(Settings { on: true, ..Default::default() });
    let revision = stage(&chief, "message", "message");
    let pic = picture();
    let date = at("2026-02-16T09:00:00Z[UTC]");
    let original = Action { request: "first".into(), id: "message".into(), action: "approve".into(),
        text: Some("  First line\nSecond line\n".into()), revision: revision.clone(), ..Default::default() };
    let other_tap = Action { request: "second".into(), id: "message".into(), action: "approve".into(), revision, ..Default::default() };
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
        assert_eq!(two.decide(&other_tap, p, t, |_, _, _| panic!("sent twice"), |_, _, _| unreachable!()).unwrap_err(), super::super::CHANGED);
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
    let chief = dir.chief(Settings { on: true, ..Default::default() });
    let revision = stage(&chief, "message", "message");
    let pic = picture();
    let now = at("2026-02-16T09:00:00Z[UTC]");
    let mut approve = Action { request: "lost".into(), id: "message".into(), action: "approve".into(), revision, ..Default::default() };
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
    let chief = dir.chief(Settings { on: true, ..Default::default() });
    let revision = stage(&chief, "message", "message");
    let mut pic = picture();
    pic.projects[0].sessions.clear();
    let date = at("2026-02-16T09:00:00Z[UTC]");
    let approve = Action { request: "stale".into(), id: "message".into(), action: "approve".into(), revision, ..Default::default() };
    assert_eq!(chief.decide(&approve, &pic, &date, |_, _, _| panic!("sent to stale session"), |_, _, _| unreachable!()).unwrap()["status"], "waiting");
    let note = serde_json::from_value(json!({"id": "one-note", "scope":"you", "kind":"preference",
        "text":"Keep reports short.", "from":"A local transcript"})).unwrap();
    chief.change(|s| { s.notes.push(note); Ok(()) }).unwrap();
    assert!(brain::entries(dir.path(), "you").unwrap().is_empty());
    let revision = chief.state().unwrap().notes[0].revision();
    let edit = Action { request: "edit-note".into(), id: "one-note".into(), action: "edit".into(),
        text: Some("Keep release reports short.".into()), until: Some("2027-01-01".into()), revision: revision.clone(), ..Default::default() };
    chief.review_note(&edit, &pic).unwrap();
    assert!(brain::entries(dir.path(), "you").unwrap().is_empty());
    let mut keep = Action { request: "keep-note".into(), id: "one-note".into(), action: "keep".into(), revision, ..Default::default() };
    assert_eq!(chief.review_note(&keep, &pic).unwrap_err(), super::super::CHANGED);
    assert!(brain::entries(dir.path(), "you").unwrap().is_empty());
    keep.revision = chief.view()["notesToCheck"][0]["revision"].as_str().unwrap().to_owned();
    chief.review_note(&keep, &pic).unwrap();
    chief.review_note(&keep, &pic).unwrap();
    let entries = brain::entries(dir.path(), "you").unwrap();
    assert_eq!(entries.len(), 1);
    assert_eq!((&*entries[0].text, &*entries[0].until), ("Keep release reports short.", "2027-01-01"));
}

#[test]
fn different_request_ids_cannot_repeat_a_decided_idea() {
    let dir = Temp::new();
    let chief = dir.chief(Settings { on: true, ..Default::default() });
    let revision = stage(&chief, "idea", "idea");
    let pic = picture();
    let date = at("2026-02-16T09:00:00Z[UTC]");
    let mut action = Action { request: "first".into(), id: "idea".into(), action: "approve".into(), revision, ..Default::default() };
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
    let chief = dir.chief(Settings { on: true, ..Default::default() });
    let revision = stage(&chief, "message", "message");
    let now = at("2026-02-16T09:00:00Z[UTC]");
    let mut action = Action { request: "first".into(), id: "message".into(), action: "approve".into(), revision, ..Default::default() };
    let pic = picture();
    let reply = chief.decide(&action, &pic, &now, |_, _, _| Err(Delivery::NotSent("Session gone".into())), |_, _, _| unreachable!()).unwrap();
    assert_eq!(reply, json!({"status":"waiting","reason":"Session gone"}));
    assert_eq!(chief.decide(&action, &pic, &now, |_, _, _| panic!("same request replayed"), |_, _, _| unreachable!()).unwrap(), reply);
    action.request = "new-approval".into();
    assert_eq!(chief.decide(&action, &pic, &now, |_, _, _| Ok(()), |_, _, _| unreachable!()).unwrap()["status"], "approved");
}

#[test]
fn a_changed_suggestion_cannot_be_sent_or_declined_using_the_old_revision() {
    let dir = Temp::new();
    let chief = dir.chief(Settings { on: true, ..Default::default() });
    let revision = stage(&chief, "message", "message");
    let pic = picture();
    let now = at("2026-02-16T09:00:00Z[UTC]");
    let edited = Action { request: "edit".into(), id: "message".into(), action: "approve".into(),
        text: Some("Second version".into()), revision: revision.clone(), ..Default::default() };
    chief.decide(&edited, &pic, &now, |_, _, _| Err(Delivery::NotSent("Gone".into())), |_, _, _| unreachable!()).unwrap();
    for action in ["approve", "decline"] {
        let old = Action { request: action.into(), id: "message".into(), action: action.into(), revision: revision.clone(), ..Default::default() };
        let error = chief.decide(&old, &pic, &now, |_, _, _| panic!("sent against an old revision"), |_, _, _| unreachable!()).unwrap_err();
        assert_eq!(error, super::super::CHANGED);
    }
    assert_eq!(chief.view()["suggestions"][0]["text"], "Second version");
    assert!(chief.state().unwrap().declined.is_empty());
}

#[test]
fn invalid_questions_are_refused_before_queueing() {
    let home = Temp::new();
    let chief = home.chief(Settings { on: true, ..Default::default() });
    let now = at("2026-02-16T09:00:00Z[UTC]");
    for question in ["a\u{1}b".into(), "a\nb".into(), " ".into(), "🎯".repeat(900), "x".repeat(1_501)] {
        let command = Action { request: "ask".into(), question, ..Default::default() };
        assert!(chief.ask(&command, &now).is_err());
    }
    assert!(chief.state().unwrap().events.is_empty());
}

#[test]
fn the_switch_removes_the_picture_and_off_observation_does_not_write() {
    let home = Temp::new();
    let chief = home.chief(Settings { on: true, ..Default::default() });
    let mut pic = picture();
    pic.projects[0].sessions[0].last = "unused chat detail".into();
    pic.projects[0].sessions[0].doing = "unused command".into();
    chief.observe(&pic).unwrap();
    let picture_file = home.path().join(super::super::PICTURE);
    let saved = std::fs::read_to_string(&picture_file).unwrap();
    assert!(!saved.contains("unused"));
    assert_eq!(store::read_in::<Picture>(home.path(), super::super::PICTURE).unwrap().projects[0].sessions[0].at.thread, "session");
    assert_eq!(chief.settings_action("off", &json!({"on": false}), &pic).unwrap()["ok"], true);
    assert!(!picture_file.exists());
    let ledger_file = home.path().join(super::super::STATE);
    let before = std::fs::read(&ledger_file).unwrap();
    chief.observe(&pic).unwrap();
    chief.probe().unwrap();
    chief.work().unwrap();
    assert!(!picture_file.exists());
    assert_eq!(std::fs::read(ledger_file).unwrap(), before);
    let now = at("2026-02-16T10:00:00Z[UTC]");
    assert_eq!(chief.wake(&pic, &|| now.clone(), true, &|_, _| panic!("ran while off")).unwrap_err(), "Switch on the Chief first");
}

#[test]
fn disabled_actions_refuse_before_touching_state_or_sending() {
    let home = Temp::new();
    let chief = home.chief(Settings { on: true, ..Default::default() });
    let pic = picture();
    let revision = stage(&chief, "message", "message");
    chief.settings_action("off", &json!({"on":false}), &pic).unwrap();
    let path = home.path().join(super::super::STATE);
    let before = std::fs::read(&path).unwrap();
    let now = Zoned::now();
    let action = Action { request: "blocked".into(), id: "message".into(), revision, action: "approve".into(), ..Default::default() };
    assert_eq!(chief.decide(&action, &pic, &now, |_, _, _| panic!("send while off"), |_, _, _| panic!("add while off")).unwrap_err(), super::super::OFF);
    assert_eq!(chief.ask(&action, &now).unwrap_err(), super::super::OFF);
    assert_eq!(chief.review_note(&action, &pic).unwrap_err(), super::super::OFF);
    assert_eq!(chief.edit_brain(&action, &pic).unwrap_err(), super::super::OFF);
    assert_eq!(chief.queue_learning(Action::default()).unwrap_err(), super::super::OFF);
    assert_eq!(chief.estimate_learning(Action::default()).unwrap_err(), super::super::OFF);
    assert_eq!(before, std::fs::read(path).unwrap());
    assert!(chief.brain_list("you", &pic).is_ok());
}

#[test]
fn switch_off_survives_picture_removal_failure_and_cleanup_retries() {
    let home = Temp::new();
    let chief = home.chief(Settings { on: true, ..Default::default() });
    let pic = picture();
    let path = home.path().join(super::super::PICTURE);
    std::fs::create_dir(&path).unwrap();
    assert_eq!(chief.settings_action("off", &json!({"on":false}), &pic).unwrap()["ok"], true);
    assert!(!chief.is_on());
    assert!(chief.remove_picture_if_off().is_err());
    std::fs::remove_dir(&path).unwrap();
    std::fs::write(&path, b"old picture").unwrap();
    chief.remove_picture_if_off().unwrap();
    assert!(!path.exists());
    assert_eq!(chief.settings_action("off", &json!({"on":false}), &pic).unwrap()["ok"], true);
}

#[test]
fn settings_refuse_invalid_requests_and_reconcile_an_unclear_receipt_without_reapplying_it() {
    let home = Temp::new();
    let chief = home.chief(Settings { on: true, ..Default::default() });
    let pic = picture();
    assert!(chief.settings_action("invalid", &json!({"dailyRuns":2000}), &pic).is_err());
    assert_eq!(chief.settings_action("invalid", &json!({"dailyRuns":4}), &pic).unwrap()["ok"], true);
    let current = chief.settings().unwrap();
    chief.change(|s| {
        Chief::receipt(s, "matching", json!({"status":"mayHaveChanged", "desired":settings_json(current.clone())}));
        Chief::receipt(s, "different", json!({"status":"mayHaveChanged", "desired":settings_json(Settings { on:false, ..current })}));
        Ok(())
    }).unwrap();
    assert_eq!(chief.settings_action("matching", &json!({"dailyRuns":4}), &pic).unwrap()["ok"], true);
    assert_eq!(chief.settings_action("different", &json!({"on":false}), &pic).unwrap()["status"], "refused");
    assert!(chief.is_on());
}

#[test]
fn missing_revisions_request_an_update_and_stale_revisions_request_a_reload() {
    let home = Temp::new();
    let chief = home.chief(Settings { on: true, ..Default::default() });
    stage(&chief, "message", "message");
    let pic = picture();
    let now = Zoned::now();
    for (revision, wanted) in [("", super::super::UPDATE_BOARD), ("old", super::super::CHANGED)] {
        let command = Action { request: "check".into(), id: "message".into(), revision: revision.into(), action: "approve".into(), ..Default::default() };
        assert_eq!(chief.decide(&command, &pic, &now, |_, _, _| unreachable!(), |_, _, _| unreachable!()).unwrap_err(), wanted);
    }
}
