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
        Chief::new(self.0.clone())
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
    let picture = picture();
    let morning = at("2026-11-01T07:55:00-05:00[America/New_York]");
    let afternoon = at("2026-11-01T16:00:00-05:00[America/New_York]");
    let calls = Cell::new(0);
    let runner = |_: &Path, call: agents::ChiefCall<'_>| {
        assert!(matches!(call.tools, agents::Tools::None));
        calls.set(calls.get() + 1);
        agents::ChiefReply { cost: Some(0.02), output: Ok(json!({ "headline": {"text": "Catalog is ready.", "sources": ["[m1]"]} })) }
    };
    assert!(chief.wake(&picture, &|| morning.clone(), false, &runner).unwrap().is_none());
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
    let picture = picture();
    let first = at("2026-02-16T09:00:00Z[UTC]");
    let after_rest = at("2026-02-16T09:30:00Z[UTC]");
    let calls = Cell::new(0);
    let runner = |_: &Path, _: agents::ChiefCall<'_>| {
        calls.set(calls.get() + 1);
        let output = if calls.get() == 1 { Err("Interrupted".into()) }
            else { Ok(json!({ "headline": {"text": "Ready for review.", "sources": ["m1"]} })) };
        agents::ChiefReply { cost: Some(0.01), output }
    };
    assert!(chief.wake(&picture, &|| first.clone(), false, &runner).is_err());
    assert!(chief.wake(&picture, &|| first.clone(), false, &runner).unwrap().is_none());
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
