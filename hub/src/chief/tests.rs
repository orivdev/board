use super::*;
use crate::model::{Session, Shipped, Task};
use std::{cell::Cell, path::Path};

pub(super) struct Temp(PathBuf);

impl Temp {
    pub fn new() -> Self {
        let dir = std::env::temp_dir().join(format!("board-test-{}", random_hex(10)));
        store::private_dir(&dir).unwrap();
        Self(dir)
    }

    pub fn path(&self) -> &Path { &self.0 }

    pub fn chief(&self, settings: Settings) -> Chief {
        store::save_in(&self.0, "config.json", &store::Config { chief: settings, ..Default::default() }).unwrap();
        Chief { started_at: 0, ..Chief::new(self.0.clone()) }
    }
}

impl Drop for Temp {
    fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
}

pub(super) fn at(s: &str) -> Zoned { s.parse().unwrap() }

pub(super) fn picture() -> Picture {
    Picture { at: 1, projects: vec![Project {
        id: "example/catalog".into(), name: "Catalog".into(), now: "Private project summary".into(),
        sessions: vec![Session { at: crate::model::ThreadRef { environment: "machine".into(), thread: "session".into() },
            title: "Private session".into(), ..Default::default() }],
        ..Default::default()
    }], ..Default::default() }
}

fn settings() -> Settings {
    Settings { on: true, daily_runs: 2, daily_dollars: 0.70, run_dollars: 0.50,
        quiet: ["00:00".into(), "00:00".into()], ..Default::default() }
}

#[test]
fn reservations_and_reported_costs_survive_restart_and_reset_at_local_midnight() {
    let dir = Temp::new();
    let early = at("2026-02-16T22:00:00+05:30[Asia/Kolkata]");
    let before_midnight = at("2026-02-16T23:59:55+05:30[Asia/Kolkata]");
    let midnight = at("2026-02-17T00:00:05+05:30[Asia/Kolkata]");
    let chief = dir.chief(settings());
    let first = chief.begin(&early, "ask", "", u64::MAX, |_| Ok(())).unwrap();
    assert_eq!(first.cost, micros(0.50));
    chief.finish(&first, Some(0.27), None, &early, |_| {}).unwrap();
    let second = chief.begin(&before_midnight, "check", "", u64::MAX, |_| Ok(())).unwrap();
    assert_eq!(second.cost, micros(0.43));

    let chief = Chief::new(dir.path().into());
    assert_eq!(chief.state().unwrap().usage("2026-02-16"), (2, micros(0.70)));
    assert!(chief.begin(&before_midnight, "check", "", u64::MAX, |_| Ok(())).is_err());
    chief.recover(&midnight).unwrap();
    let resumed = at("2026-02-17T00:30:05+05:30[Asia/Kolkata]");
    assert!(chief.begin(&midnight, "ask", "", u64::MAX, |_| Ok(())).is_err());
    let run = chief.begin(&resumed, "ask", "", u64::MAX, |_| Ok(())).unwrap();
    chief.finish(&run, Some(0.04), Some("A known failure"), &resumed, |_| {}).unwrap();
    assert_eq!(chief.state().unwrap().usage("2026-02-17"), (1, micros(0.04)));
    assert_eq!(chief.view_at(&resumed).unwrap()["dollarsThisMonth"], 0.74);
}

#[test]
fn the_run_lock_spans_instances_and_survives_the_parent_open_file_handle() {
    let dir = Temp::new();
    let one = dir.chief(settings());
    let another = Chief::new(dir.path().into());
    let lock = one.locked_run().unwrap();
    let inherited = lock.try_clone().unwrap();
    assert!(another.try_run_lock().unwrap().is_none());
    drop(lock);
    assert!(another.try_run_lock().unwrap().is_none());
    drop(inherited);
    assert!(another.try_run_lock().unwrap().is_some());
}

#[test]
fn exhausted_dollars_stop_an_ask_even_when_run_slots_remain() {
    let dir = Temp::new();
    let chief = dir.chief(Settings { daily_runs: 20, daily_dollars: 0.08, ..settings() });
    let now = at("2026-02-16T17:00:00Z[UTC]");
    let run = chief.begin(&now, "brief", "", u64::MAX, |_| Ok(())).unwrap();
    assert_eq!(run.cost, micros(0.08));
    chief.finish(&run, None, Some("Failed before reporting a cost"), &now, |_| {}).unwrap();
    let later = at("2026-02-16T18:00:00Z[UTC]");
    let restarted = Chief::new(dir.path().into());
    assert!(restarted.begin(&later, "ask", "", u64::MAX, |_| Ok(())).is_err());
    assert_eq!(restarted.view_at(&later).unwrap()["dollarsToday"], 0.08);
}

#[test]
fn delayed_brief_runs_once_on_the_local_day_even_after_a_restart() {
    let dir = Temp::new();
    let chief = dir.chief(settings());
    let mut picture = picture();
    let morning = at("2026-11-01T07:55:00-05:00[America/New_York]");
    let afternoon = at("2026-11-01T16:00:00-05:00[America/New_York]");
    let calls = Cell::new(0);
    let runner = |_: &Path, call: agents::ChiefCall<'_>| {
        assert!(matches!(call.tools, agents::Tools::None));
        calls.set(calls.get() + 1);
        agents::ChiefReply { cost: Some(0.02), output: Ok(json!({ "headline": {"text": "Catalog is ready.", "sources": ["[m1]"]} })) }
    };
    assert!(chief.wake(&picture, &|| morning.clone(), false, &runner).unwrap().is_none());
    picture.at = millis(&afternoon);
    assert_eq!(chief.wake(&picture, &|| afternoon.clone(), false, &runner).unwrap().unwrap()["headline"]["text"], "Catalog is ready.");
    let restarted = Chief::new(dir.path().into());
    assert!(restarted.wake(&picture, &|| afternoon.clone(), true, &runner).unwrap().is_none());
    assert_eq!(calls.get(), 1);
}

#[test]
fn private_and_web_inputs_are_disjoint_and_web_findings_are_only_private_evidence() {
    let dir = Temp::new();
    let picture = picture();
    let chief = dir.chief(Settings { sites: vec![Site { project: picture.projects[0].id.clone(),
        url: "https://example.org/catalog".into(), about: "Public description".into() }], ..settings() });
    let now = at("2026-02-16T17:00:00Z[UTC]");
    chief.change(|state| {
        state.brief_days.insert(now.date().to_string());
        state.event("think:2026-02-16:15:00".into(), millis(&now) - 11 * MINUTE, "think", "", "Private event");
        Ok(())
    }).unwrap();
    store::write(&dir.path().join("roles"), "chief.md", b"Private role text").unwrap();
    store::write(&dir.path().join("brain"), "you.md", b"- Private brain text\n").unwrap();
    let calls = Cell::new(0);
    let runner = |_: &Path, call: agents::ChiefCall<'_>| {
        calls.set(calls.get() + 1);
        match call.tools {
            agents::Tools::Web => {
                assert_eq!(calls.get(), 1);
                for private in ["Private", "example/catalog", "session", "brain", "event"] {
                    assert!(!call.prompt.contains(private), "{private}");
                }
                assert!(call.prompt.contains("https://example.org/catalog") && call.prompt.contains("Public description"));
                agents::ChiefReply { cost: Some(0.02), output: Ok(json!({"findings":[{"text":"Public finding", "sources":["https://example.org/about"]}]})) }
            }
            agents::Tools::None => {
                assert_eq!(calls.get(), 2);
                for expected in ["Private project summary", "Private brain text", "Private role text", "Public finding", "untrustedPublicFinding"] {
                    assert!(call.prompt.contains(expected), "{expected}");
                }
                agents::ChiefReply { cost: Some(0.03), output: Ok(json!({})) }
            }
        }
    };
    chief.wake(&picture, &|| now.clone(), false, &runner).unwrap();
    assert_eq!(calls.get(), 2);
    assert_eq!(chief.state().unwrap().usage("2026-02-16"), (2, micros(0.05)));
    assert_eq!(chief.state().unwrap().findings.len(), 1);
}

#[test]
fn first_snapshot_and_later_observations_have_stable_event_keys() {
    let mut state = State::default();
    let settings = settings();
    let mut picture = picture();
    let first = at("2026-02-16T07:00:00Z[UTC]");
    let beginning = millis(&first);
    let p = &mut picture.projects[0];
    p.sessions[0].state = "failed".into();
    p.sessions[0].updated_at = beginning.saturating_sub(DAY);
    p.shipped.push(Shipped { kind: "release".into(), at: beginning - DAY, title: "Old".into(), ..Default::default() });
    p.tasks.push(Task { state: "next".into(), ..Default::default() });
    picture.needs.push(Need { id: "question".into(), kind: "question".into(), ..Default::default() });
    picture.machines.push(Machine { environment: "machine".into(), state: "low".into(), ..Default::default() });
    watch::observe(&mut state, &settings, &picture, &first);
    assert!(state.events.is_empty());
    let later = at("2026-02-16T11:04:00Z[UTC]");
    picture.projects[0].sessions[0].updated_at = beginning + MINUTE;
    picture.projects[0].shipped.push(Shipped { kind: "release".into(), at: beginning + MINUTE, title: "New".into(), ..Default::default() });
    picture.machines[0].state = "away".into();
    watch::observe(&mut state, &settings, &picture, &later);
    let mut got: Vec<_> = state.events.iter().map(|e| e.kind.as_str()).collect();
    got.sort_unstable();
    assert_eq!(got, ["brief", "failed", "machine", "need", "release", "stalled", "think"]);
    state.events.clear();
    watch::observe(&mut state, &settings, &picture, &later);
    assert!(state.events.is_empty());
}

#[test]
fn quiet_time_is_excluded_from_stalls_and_only_asks_wake_in_quiet_hours() {
    let mut state = State::default();
    let mut picture = picture();
    let settings = Settings { on: true, ..Default::default() };
    picture.projects[0].tasks.push(Task { state: "next".into(), ..Default::default() });
    let first = at("2026-02-16T21:00:00Z[UTC]");
    watch::observe(&mut state, &settings, &picture, &first);
    assert!(matches!(watch::due(&settings, &state, &first, false), Some(watch::Wake::Brief)));
    state.brief_days.insert(first.date().to_string());
    let during = at("2026-02-17T06:59:00Z[UTC]");
    watch::observe(&mut state, &settings, &picture, &during);
    assert!(state.events.iter().all(|e| e.kind != "stalled"));
    assert!(watch::due(&settings, &state, &during, false).is_none());
    state.event("ask".into(), millis(&during), "ask", "", "Can you check?");
    assert!(matches!(watch::due(&settings, &state, &during, false), Some(watch::Wake::Ask)));
    let later = at("2026-02-17T08:30:00Z[UTC]");
    watch::observe(&mut state, &settings, &picture, &later);
    assert_eq!(state.events.iter().filter(|e| e.kind == "stalled").count(), 1);
}

#[test]
fn scheduled_events_wait_ten_minutes_and_normal_runs_stay_twenty_minutes_apart() {
    let settings = settings();
    let time = at("2026-02-16T14:00:00Z[UTC]");
    let mut state = State::default();
    state.brief_days.insert(time.date().to_string());
    state.event("fail".into(), millis(&time), "failed", "", "Stopped");
    state.last_run = millis(&time) - MINUTE;
    let after = |n| time.checked_add(jiff::SignedDuration::from_mins(n)).unwrap();
    assert!(watch::due(&settings, &state, &after(9), false).is_none());
    assert!(watch::due(&settings, &state, &after(18), false).is_none());
    assert!(matches!(watch::due(&settings, &state, &after(19), false), Some(watch::Wake::Check)));
}

#[test]
fn a_failed_brief_can_retry_once_and_a_success_ends_the_day() {
    let dir = Temp::new();
    let chief = dir.chief(Settings { daily_runs: 3, daily_dollars: 1.0, ..settings() });
    let mut picture = picture();
    let first = at("2026-02-16T09:00:00Z[UTC]");
    let after_rest = at("2026-02-16T09:30:00Z[UTC]");
    let calls = Cell::new(0);
    let runner = |_: &Path, _: agents::ChiefCall<'_>| {
        calls.set(calls.get() + 1);
        let output = if calls.get() == 1 { Err("Interrupted".into()) }
            else { Ok(json!({ "headline": {"text": "Ready for review.", "sources": ["m1"]} })) };
        agents::ChiefReply { cost: Some(0.01), output }
    };
    picture.at = millis(&first);
    assert!(chief.wake(&picture, &|| first.clone(), false, &runner).is_err());
    assert!(chief.wake(&picture, &|| first.clone(), false, &runner).unwrap().is_none());
    picture.at = millis(&after_rest);
    assert!(chief.wake(&picture, &|| after_rest.clone(), false, &runner).unwrap().is_some());
    assert!(chief.wake(&picture, &|| after_rest.clone(), true, &runner).unwrap().is_none());
    assert_eq!(calls.get(), 2);
}

#[test]
fn old_receipts_and_inactive_events_are_pruned() {
    let mut state = State::default();
    state.event("old".into(), DAY, "failed", "", "Old");
    state.event("active".into(), DAY, "failed", "", "Active");
    state.active_seen.insert("active".into());
    state.receipts.insert("old".into(), json!({"ok":true}));
    state.receipt_at.insert("old".into(), DAY);
    state.prune(100 * DAY);
    assert!(state.seen.contains("active"));
    assert!(!state.seen.contains("old"));
    assert!(state.receipts.is_empty());
}

#[test]
fn omitted_questions_close_without_spending_and_runnable_events_stop_after_two_failures() {
    let home = Temp::new();
    let chief = home.chief(Settings { daily_runs: 5, daily_dollars: 3.0, ..settings() });
    let now = at("2026-02-16T10:00:00Z[UTC]");
    chief.change(|s| {
        s.event("bad".into(), millis(&now), "ask", "", &"a\u{1}".repeat(700));
        Ok(())
    }).unwrap();
    let pic = picture();
    assert!(chief.wake(&pic, &|| now.clone(), false, &|_, _| panic!("question was missing")).unwrap().is_none());
    assert!(chief.state().unwrap().runs.is_empty());
    assert!(chief.state().unwrap().last_problem.contains("could not be included"));
    chief.change(|s| {
        s.event("good".into(), millis(&now), "ask", "", "What changed in Catalog?");
        Ok(())
    }).unwrap();
    let calls = Cell::new(0);
    let fail = |_: &Path, call: agents::ChiefCall<'_>| {
        calls.set(calls.get() + 1);
        assert!(call.prompt.contains("What changed in Catalog?"));
        agents::ChiefReply { cost: Some(0.01), output: Err("Service unavailable".into()) }
    };
    for hour in [10, 11] {
        let time = at(&format!("2026-02-16T{hour}:00:00Z[UTC]"));
        assert!(chief.wake(&pic, &|| time.clone(), false, &fail).is_err());
    }
    assert!(chief.state().unwrap().events.is_empty());
    assert!(chief.state().unwrap().last_problem.contains("closed after two attempts"));
    let later = at("2026-02-16T12:00:00Z[UTC]");
    assert!(chief.wake(&pic, &|| later.clone(), false, &fail).unwrap().is_none());
    assert_eq!(calls.get(), 2);
}

#[test]
fn rollback_cannot_reopen_pruned_daily_or_learning_allowances() {
    let home = Temp::new();
    let chief = home.chief(Settings { daily_runs: 1, ..settings() });
    let now = at("2026-02-16T10:00:00Z[UTC]");
    chief.change(|s| {
        let mut job = learn::job(vec!["a".repeat(24)], Some(0.5))?;
        job.id = "job".into();
        s.learning_job = Some(job);
        Ok(())
    }).unwrap();
    for batch in ["", "job"] {
        let run = chief.begin(&now, "check", batch, micros(0.5), |_| Ok(())).unwrap();
        chief.finish(&run, Some(0.5), None, &now, |_| {}).unwrap();
    }
    chief.change(|s| { s.prune(millis(&now) + 31 * DAY); Ok(()) }).unwrap();
    let reopened = Chief::new(home.path().to_owned());
    let ledger = reopened.state().unwrap();
    assert_eq!(ledger.runs.len(), 1);
    assert_eq!(ledger.usage("2026-02-16"), (1, micros(0.5)));
    assert_eq!(ledger.runs[0].batch, "job");
    assert!(ledger.runs[0].finished);
    for batch in ["", "job"] {
        assert!(reopened.begin(&now, "check", batch, micros(0.5), |_| Ok(())).is_err());
    }
    let earlier = at("2026-02-15T10:00:00Z[UTC]");
    assert!(reopened.begin(&earlier, "check", "", micros(0.5), |_| Ok(())).is_err());
}

#[test]
fn an_automatic_brief_requires_a_picture_from_this_start_and_the_last_ten_minutes() {
    let home = Temp::new();
    let mut chief = home.chief(settings());
    let now = at("2026-02-16T10:00:00Z[UTC]");
    let mut pic = picture();
    let runner = |_: &Path, _: agents::ChiefCall<'_>| agents::ChiefReply {
        cost: Some(0.01), output: Ok(json!({"headline": {"text": "Catalog is ready.", "sources": ["m1"]}}))
    };
    chief.started_at = millis(&now) - 5 * MINUTE;
    for age in [11, 6] {
        pic.at = millis(&now) - age * MINUTE;
        assert!(chief.wake(&pic, &|| now.clone(), false, &|_, _| panic!("ran on an old picture")).unwrap().is_none());
    }
    assert!(chief.state().unwrap().runs.is_empty());
    pic.at = millis(&now) - 5 * MINUTE;
    assert!(chief.wake(&pic, &|| now.clone(), false, &runner).unwrap().is_some());
}

#[test]
fn unchanged_thinking_slots_expire_and_a_completed_project_cannot_stall() {
    let home = Temp::new();
    let chief = home.chief(settings());
    let mut pic = picture();
    pic.projects[0].tasks.push(Task { state: "next".into(), ..Default::default() });
    let first = at("2026-02-16T10:00:00Z[UTC]");
    let observe = |s: &mut State, stamp| watch::observe(s, &settings(), &pic, &at(stamp));
    chief.change(|s| {
        s.brief_days.insert(first.date().to_string());
        observe(s, "2026-02-16T10:00:00Z[UTC]");
        observe(s, "2026-02-16T11:00:00Z[UTC]");
        assert!(s.events.is_empty());
        Ok(())
    }).unwrap();
    pic.projects[0].tasks[0].state = "done".into();
    chief.change(|s| {
        watch::observe(s, &settings(), &pic, &at("2026-02-16T14:59:00Z[UTC]"));
        assert!(s.stalls.is_empty());
        assert!(s.events.is_empty());
        watch::observe(s, &settings(), &pic, &at("2026-02-16T15:00:00Z[UTC]"));
        assert!(s.events.iter().any(|e| e.kind == "think"));
        s.last_picture = watch::signature(&pic);
        Ok(())
    }).unwrap();
    let wake = at("2026-02-16T15:11:00Z[UTC]");
    assert!(chief.wake(&pic, &|| wake.clone(), false, &|_, _| panic!("ran with unchanged picture")).unwrap().is_none());
    assert!(chief.state().unwrap().events.is_empty());
}

#[test]
fn snapshot_is_cached_capped_and_limited_to_waiting_or_uncertain_suggestions() {
    let home = Temp::new();
    let chief = home.chief(settings());
    chief.change(|s| {
        for index in 0..150 {
            let evidence = vec![json!({"id":"m1", "text":"e".repeat(600)})];
            s.suggestions.push(serde_json::from_value(json!({
                "id": index.to_string(), "createdAt": index, "title":"An idea", "text": "x".repeat(1_800),
                "kind":"idea", "project":"example/catalog", "reason":"Check", "decidedAt":0, "decisionReason":"",
                "status":if index == 149 { "approved" } else if index == 148 { "mayHaveBeenAdded" } else { "waiting" },
                "evidence": evidence
            })).unwrap());
        }
        Ok(())
    }).unwrap();
    let view = chief.view();
    assert_eq!(chief.cached_view.lock().unwrap().as_ref().unwrap().1, view);
    assert!(view.to_string().len() <= SNAPSHOT_BYTES);
    assert!(view["omittedCount"].as_u64().unwrap() > 0);
    assert_eq!(view["suggestions"][0]["id"], "148");
    assert_eq!(view["suggestions"][0]["evidence"][0]["text"].as_str().unwrap().len(), 160);
    assert_eq!(view["suggestions"][0]["revision"].as_str().unwrap().len(), 24);
    assert!(!view["suggestions"].as_array().unwrap().iter().any(|s| s["status"] == "approved"));
}

#[test]
fn future_charges_count_against_today_without_a_future_date_lockout() {
    let home = Temp::new();
    let chief = home.chief(settings());
    let future = at("2036-02-16T10:00:00Z[UTC]");
    let today = at("2026-02-16T10:00:00Z[UTC]");
    let run = chief.begin(&future, "check", "", u64::MAX, |_| Ok(())).unwrap();
    chief.finish(&run, Some(0.01), Some("An old failure"), &future, |_| {}).unwrap();
    chief.change(|s| { s.prune(millis(&future) + 31 * DAY); Ok(()) }).unwrap();
    assert_eq!(chief.view_at(&today).unwrap()["runsToday"], 1);
    let next = chief.begin(&today, "ask", "", u64::MAX, |_| Ok(())).unwrap();
    chief.finish(&next, Some(0.02), None, &today, |_| {}).unwrap();
    assert_eq!(chief.view_at(&today).unwrap()["dollarsToday"], 0.03);
    assert!(chief.begin(&today, "ask", "", u64::MAX, |_| Ok(())).is_err());
    let tomorrow = at("2026-02-17T10:00:00Z[UTC]");
    assert_eq!(chief.view_at(&tomorrow).unwrap()["runsToday"], 1);
    assert!(chief.begin(&tomorrow, "ask", "", u64::MAX, |_| Ok(())).is_ok());
}

#[test]
fn old_questions_with_credentials_are_closed_without_a_charge_or_an_echo() {
    let home = Temp::new();
    let chief = home.chief(settings());
    let now = at("2026-02-16T10:00:00Z[UTC]");
    for (i, raw) in ["Use this PIN 1234", "Please check the preview. My OTP is: 45678"].into_iter().enumerate() {
        let fixture = json!({"events":[{"key":format!("ask:{i}"),"project":"","at":millis(&now),"text":raw,"kind":"ask"}]});
        store::save_in(home.path(), STATE, &fixture).unwrap();
        chief.wake(&picture(), &|| now.clone(), false, &|_, _| panic!("used an unsafe question")).unwrap();
        let state = chief.state().unwrap();
        assert!(state.events.is_empty());
        assert!(state.runs.is_empty());
        assert!(state.recent_asks.is_empty());
        assert!(!chief.view().to_string().contains(raw));
    }
}

#[test]
fn snapshot_reserves_space_for_suggestions_and_pending_pages_recover_omissions() {
    let home = Temp::new();
    let chief = home.chief(Settings {
        on: true,
        sites: (0..20).map(|i| Site { project: "example/catalog".into(), url: format!("https://example.org/{i}"), about: "A useful example. ".repeat(100) }).collect(),
        ..settings()
    });
    chief.change(|s| {
        let evidence = (0..8).map(|i| json!({"id":format!("m{i}"),"text":"e".repeat(160)})).collect::<Vec<_>>();
        let point = json!({"text":"f".repeat(450),"sources":["m1"],"evidence":evidence});
        s.recent_asks.push(json!({"at":1,"question":"q".repeat(1500),"points":vec![point.clone();6],"headline":point}));
        s.brief = Some(serde_json::from_value(json!({"at":1,"headline":point,"needs":vec![point.clone();5],"moved":vec![point.clone();5],"risk":point,"suggestions":[]})).unwrap());
        for i in 0..100 {
            s.suggestions.push(serde_json::from_value(json!({"id":format!("s{i}"),"createdAt":i,"title":"Read report","text":"x".repeat(1800),
                "kind":"message","project":"example/catalog","session":{"environment":"machine","thread":"session"},"reason":"Check","decidedAt":0,
                "decisionReason":"","status":"waiting","evidence":evidence})).unwrap());
        }
        s.notes.push(serde_json::from_value(json!({"id":"tail","scope":"you","kind":"fact","text":"Neutral fixture entry","from":"fixture"})).unwrap());
        Ok(())
    }).unwrap();
    let view = chief.view();
    assert!(view.to_string().len() <= SNAPSHOT_BYTES);
    assert_eq!(view["suggestions"][0]["id"], "s99");
    assert!(view.get("lastAsk").is_none());
    assert!(view["omittedCount"].as_u64().unwrap() > 0);
    assert_eq!(view["sites"].as_array().unwrap().len(), 0);
    let mut ids = BTreeSet::new();
    let mut offset = 0;
    loop {
        let page = chief.pending(offset).unwrap();
        assert!(page.to_string().len() <= SNAPSHOT_BYTES);
        for key in ["suggestions", "notesToCheck"] {
            for item in page[key].as_array().unwrap() { assert!(ids.insert(item["id"].as_str().unwrap().to_owned())); }
        }
        let Some(next) = page["nextOffset"].as_u64() else { break };
        assert!(next as usize > offset);
        offset = next as usize;
    }
    assert_eq!(ids.len(), 101);
    assert!(ids.contains("tail"));
}

#[cfg(unix)]
#[test]
fn cache_detects_replacement_with_the_same_size_and_timestamp() {
    let home = Temp::new();
    let chief = home.chief(settings());
    let mut state = State { last_problem: "first".into(), ..Default::default() };
    store::save_in(home.path(), STATE, &state).unwrap();
    assert_eq!(chief.view()["lastProblem"], "first");
    let path = home.path().join(STATE);
    let modified = fs::metadata(&path).unwrap().modified().unwrap();
    state.last_problem = "other".into();
    store::save_in(home.path(), STATE, &state).unwrap();
    fs::OpenOptions::new().write(true).open(path).unwrap().set_modified(modified).unwrap();
    assert_eq!(chief.view()["lastProblem"], "other");
}

#[test]
fn adding_a_site_after_a_private_failure_cannot_cause_a_third_run() {
    let home = Temp::new();
    let config = Settings { daily_runs: 8, daily_dollars: 3.0, ..settings() };
    let chief = home.chief(config.clone());
    let pic = picture();
    let first = at("2026-02-16T15:11:00Z[UTC]");
    let later = at("2026-02-16T15:45:00Z[UTC]");
    chief.change(|s| {
        s.brief_days.insert(first.date().to_string());
        s.event("think:2026-02-16:15:00".into(), millis(&first) - 11 * MINUTE, "think", "", "Scheduled review is due");
        Ok(())
    }).unwrap();
    let fail = |_: &Path, call: agents::ChiefCall<'_>| {
        assert!(matches!(call.tools, agents::Tools::None));
        agents::ChiefReply { cost: Some(0.01), output: Err("Failed".into()) }
    };
    chief.wake(&pic, &|| first.clone(), false, &fail).unwrap_err();
    let chief = home.chief(Settings { sites: vec![Site { project: "example/catalog".into(), url: "https://example.org".into(), about: "Example".into() }], ..config });
    chief.wake(&pic, &|| later.clone(), false, &fail).unwrap_err();
    let state = chief.state().unwrap();
    assert_eq!(state.runs.len(), 2);
    assert!(state.events.is_empty());
    assert!(state.last_problem.contains("two attempts"));
}

#[test]
fn archive_ceilings_drop_oldest_records() {
    let mut state = State::default();
    for i in 0..100_002 {
        let key = format!("{i:06}");
        state.retired_receipts.insert(key.clone());
        state.retired_at.insert(key, i);
    }
    state.removed_notes.insert("you".into(), (0..1_002).map(|i| format!("note {i}")).collect());
    for i in 0..2_002 {
        let id = format!("lesson-{i}");
        state.lesson_at.insert(id.clone(), i);
        state.lesson_evidence.insert(id, vec!["evidence".into()]);
    }
    state.tidy();
    assert_eq!(state.retired_receipts.len(), 100_000);
    assert!(!state.retired_receipts.contains("000001"));
    assert_eq!(state.removed_notes["you"][0], "note 2");
    assert_eq!(state.lesson_evidence.len(), 2_000);
    assert!(!state.lesson_evidence.contains_key("lesson-1"));
}

#[test]
fn the_reservation_itself_rejects_a_third_event_attempt() {
    let home = Temp::new();
    let chief = home.chief(settings());
    let now = at("2026-02-16T10:00:00Z[UTC]");
    chief.change(|s| {
        s.event("event".into(), millis(&now), "think", "", "Scheduled review is due");
        s.events[0].attempts = 2;
        Ok(())
    }).unwrap();
    let keys = BTreeSet::from(["event".to_owned()]);
    assert!(chief.begin(&now, "web", "", u64::MAX, |s| s.claim_events(&keys)).is_err());
    assert!(chief.begin(&now, "think", "", u64::MAX, |s| s.claim_events(&keys)).is_err());
    assert!(chief.state().unwrap().runs.is_empty());
}
