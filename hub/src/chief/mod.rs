//! The Chief's watcher, budget and review queue. Only owner actions can write to the brain or send.

pub mod actions;
mod brain;
pub mod cli;
pub mod key;
pub mod learn;
mod reading;
mod sites;
mod watch;
#[cfg(test)]
mod tests;

use crate::{agents, model::{Machine, Need, Project, Snapshot}, random_hex, store};
use jiff::{Zoned, civil::Time};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{collections::{BTreeMap, BTreeSet}, fs, path::{Path, PathBuf}};

const MINUTE: u64 = 60_000;
const DAY: u64 = 24 * 60 * MINUTE;
const DOLLAR: f64 = 1_000_000.0;
const STATE: &str = "chief.json";
const PICTURE: &str = "chief-picture.json";
const REST: u64 = 30 * MINUTE;
const RUN_LOCK: &str = "chief-run.lock";

pub fn worker_has_lease(home: &Path) -> bool {
    #[cfg(unix)]
    {
        use std::os::{fd::AsFd, unix::fs::MetadataExt};
        let Ok(fd) = std::io::stderr().as_fd().try_clone_to_owned() else { return false };
        let (Ok(held), Ok(path)) = (fs::File::from(fd).metadata(), fs::metadata(home.join(RUN_LOCK))) else { return false };
        if held.ino() != path.ino() || held.dev() != path.dev() { return false; }
    }
    Chief::new(home.to_path_buf()).try_run_lock().is_ok_and(|lock| lock.is_none())
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub on: bool,
    pub brief_at: String,
    pub think_at: Vec<String>,
    pub daily_runs: u32,
    pub daily_dollars: f64,
    pub run_dollars: f64,
    pub brief_model: String,
    pub check_model: String,
    pub web_model: String,
    pub quiet: [String; 2],
    pub sites: Vec<Site>,
}

impl Default for Settings {
    fn default() -> Self {
        Self { on: false, brief_at: "08:00".into(), think_at: ["11:00", "15:00", "20:00"].map(String::from).into(),
            daily_runs: 20, daily_dollars: 2.0, run_dollars: 0.6, brief_model: "opus".into(),
            check_model: "sonnet".into(), web_model: "sonnet".into(),
            quiet: ["22:30".into(), "07:00".into()], sites: Vec::new() }
    }
}

#[derive(Clone, Serialize, Deserialize)]
pub struct Site {
    pub project: String,
    pub url: String,
    pub about: String,
}

impl Site {
    fn id(&self) -> String { digest(&[&self.project, &self.url]) }
}

impl Settings {
    fn validate(&self) -> Result<(), String> {
        for time in std::iter::once(&self.brief_at).chain(&self.think_at).chain(&self.quiet) {
            if time.len() != 5 || time.as_bytes()[2] != b':' || time.parse::<Time>().is_err() {
                return Err("Use 24-hour times in HH:MM format".into());
            }
        }
        if self.think_at.len() > 24 || self.sites.len() > 20 || self.daily_runs > 1_000
            || ![self.daily_dollars, self.run_dollars].into_iter().all(|d| (0.0..=1_000.0).contains(&d))
        { return Err("The Chief settings are outside the allowed limits".into()); }
        for model in [&self.brief_model, &self.check_model, &self.web_model] {
            if model.is_empty() || model.len() > 100 || !model.as_bytes()[0].is_ascii_alphanumeric()
                || !model.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.'))
                || model.contains("sk-ant-")
            { return Err("Choose a Claude model name or alias".into()); }
        }
        for site in &self.sites {
            if !sites::valid_url(&site.url) || site.about.len() > 2_000 || learn::has_secret(&site.about) {
                return Err("Use a public HTTP or HTTPS address and a short public description".into());
            }
        }
        if self.sites.iter().map(Site::id).collect::<std::collections::BTreeSet<_>>().len() != self.sites.len() {
            return Err("A site is listed more than once".into());
        }
        Ok(())
    }
}

#[derive(Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct Picture {
    pub at: u64,
    pub projects: Vec<Project>,
    pub needs: Vec<Need>,
    pub machines: Vec<Machine>,
}

impl From<Snapshot> for Picture {
    fn from(snap: Snapshot) -> Self {
        let mut projects = snap.projects;
        for p in &mut projects {
            p.places.clear();
            p.stack.clear();
            p.design = None;
            p.pulls.clear();
            p.spans.clear();
            p.sessions.retain(|s| !s.at.thread.is_empty());
        }
        Self { at: snap.at, projects, needs: snap.needs, machines: snap.machines }
    }
}

impl Picture {
    fn project(&self, id: &str) -> Option<&Project> {
        self.projects.iter().find(|p| !id.is_empty() && p.id == id)
    }
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Run {
    id: String,
    at: u64,
    day: String,
    kind: String,
    /// A reservation is also the charge if the process dies or the cost is unknown.
    cost: u64,
    #[serde(default)]
    batch: String,
    #[serde(default)]
    finished: bool,
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Event {
    key: String,
    at: u64,
    kind: String,
    project: String,
    text: String,
    #[serde(default)]
    web_done: bool,
}

#[derive(Serialize, Deserialize, Default)]
#[serde(default)]
struct State {
    enabled_at: u64,
    brief_days: BTreeSet<String>,
    brief_attempts: BTreeMap<String, u8>,
    machines: BTreeMap<String, String>,
    seen: BTreeSet<String>,
    seen_at: BTreeMap<String, u64>,
    active_seen: BTreeSet<String>,
    needs_since: BTreeMap<String, u64>,
    stalls: BTreeMap<String, u64>,
    used_sites: usize,
    sites: BTreeMap<String, sites::Health>,
    events: Vec<Event>,
    runs: Vec<Run>,
    monthly: BTreeMap<String, u64>,
    monthly_runs: BTreeMap<String, usize>,
    last_run: u64,
    rest_until: u64,
    last_picture: String,
    brief: Option<reading::Brief>,
    suggestions: Vec<reading::Suggestion>,
    notes: Vec<reading::Note>,
    removed_notes: BTreeMap<String, Vec<String>>,
    lesson_evidence: BTreeMap<String, BTreeSet<String>>,
    findings: Vec<reading::Finding>,
    declined: BTreeMap<String, Vec<String>>,
    receipts: BTreeMap<String, Value>,
    receipt_at: BTreeMap<String, u64>,
    diary: Vec<brain::Diary>,
    last_problem: String,
    last_ask: Value,
    recent_asks: Vec<Value>,
    learn_usage: BTreeMap<String, [u64; 2]>,
    learning: Option<learn::Report>,
    learning_job: Option<learn::Job>,
    learning_plans: Vec<learn::Plan>,
}

impl State {
    fn can_brief(&self, day: &str) -> bool {
        !self.brief_days.contains(day) && self.brief_attempts.get(day).copied().unwrap_or_default() < 2
    }

    fn begin_brief(&mut self, day: &str) -> Result<(), String> {
        if !self.can_brief(day) { return Err("Today's brief has been written or tried twice".into()); }
        *self.brief_attempts.entry(day.to_owned()).or_default() += 1;
        Ok(())
    }

    fn pruning_due(&self, now: u64) -> bool {
        self.runs.iter().any(|r| r.finished && now.saturating_sub(r.at) >= 30 * DAY)
            || self.suggestions.iter().any(|s| s.decided_at != 0 && now.saturating_sub(s.decided_at) >= 60 * DAY)
            || self.events.iter().any(|e| e.kind != "ask" && now.saturating_sub(e.at) >= 30 * DAY)
            || self.findings.iter().any(|f| now.saturating_sub(f.at) >= 30 * DAY)
            || self.learning_plans.iter().any(|p| !p.valid_at(now))
            || self.receipt_at.len() != self.receipts.len()
            || self.seen_at.len() != self.seen.len()
            || self.receipt_at.values().any(|&at| now.saturating_sub(at) >= 90 * DAY)
            || self.seen_at.iter().any(|(k, &at)| now.saturating_sub(at) >= 90 * DAY && !self.active_seen.contains(k))
    }

    fn prune(&mut self, now: u64) {
        self.runs.retain(|r| {
            let keep = !r.finished || now.saturating_sub(r.at) < 30 * DAY;
            if !keep {
                let total = self.monthly.entry(month(&r.day).to_owned()).or_default();
                *total = total.saturating_add(r.cost);
                if r.batch.is_empty() { *self.monthly_runs.entry(month(&r.day).to_owned()).or_default() += 1; }
            }
            keep
        });
        self.suggestions.retain(|s| s.decided_at == 0 || now.saturating_sub(s.decided_at) < 60 * DAY);
        self.events.retain(|e| e.kind == "ask" || now.saturating_sub(e.at) < 30 * DAY);
        self.findings.retain(|f| now.saturating_sub(f.at) < 30 * DAY);
        self.learning_plans.retain(|p| p.valid_at(now));
        self.receipts.retain(|key, _| now.saturating_sub(*self.receipt_at.entry(key.clone()).or_insert(now)) < 90 * DAY);
        self.receipt_at.retain(|key, _| self.receipts.contains_key(key));
        let pending: BTreeSet<_> = self.events.iter().map(|e| &e.key).collect();
        self.seen.retain(|key| {
            let at = *self.seen_at.entry(key.clone()).or_insert(now);
            now.saturating_sub(at) < 90 * DAY || self.active_seen.contains(key) || pending.contains(key)
        });
        self.seen_at.retain(|key, _| self.seen.contains(key));
    }

    fn usage(&self, day: &str) -> (usize, u64) {
        self.runs.iter().filter(|r| r.day == day && r.batch.is_empty())
            .fold((0, 0u64), |(count, cost), r| (count + 1, cost.saturating_add(r.cost)))
    }

    fn available(&self, settings: &Settings, day: &str) -> (usize, u64) {
        let (count, cost) = self.usage(day);
        ((settings.daily_runs as usize).saturating_sub(count), micros(settings.daily_dollars).saturating_sub(cost))
    }

    fn event(&mut self, key: String, at: u64, kind: &str, project: &str, message: &str) {
        if !self.seen.insert(key.clone()) { return; }
        self.seen_at.insert(key.clone(), at);
        self.events.push(Event { key, at, kind: kind.into(), project: project.into(),
            text: limited(&learn::redact_lines(message), 1_500), web_done: false });
    }

    fn recover_runs(&mut self, now: u64) {
        // Called only while holding the cross-process run lock.
        let mut interrupted = false;
        for run in self.runs.iter_mut().filter(|r| !r.finished) {
            run.finished = true;
            interrupted = true;
        }
        if interrupted {
            self.rest_until = now.saturating_add(REST);
            self.last_problem = "The previous run was interrupted. Its full budget was counted.".into();
        }
    }
}

pub enum Delivery {
    NotSent(String),
    Uncertain,
}

pub struct Chief { home: PathBuf }

impl Chief {
    pub fn new(home: PathBuf) -> Self { Self { home } }

    fn settings(&self) -> Result<Settings, String> {
        let config = store::read_in::<store::Config>(&self.home, "config.json")?.chief;
        config.validate()?;
        Ok(config)
    }

    fn state(&self) -> Result<State, String> { store::read_in(&self.home, STATE) }

    fn change<T>(&self, work: impl FnOnce(&mut State) -> Result<T, String>) -> Result<T, String> {
        let lock = store::lock_file(&self.home, "chief-state.lock")?;
        lock.lock().map_err(|_| "Could not lock the Chief state")?;
        let mut state = self.state()?;
        let result = work(&mut state)?;
        store::save_in(&self.home, STATE, &state)?;
        Ok(result)
    }

    fn try_run_lock(&self) -> Result<Option<fs::File>, String> {
        let lock = store::lock_file(&self.home, RUN_LOCK)?;
        match lock.try_lock() {
            Ok(()) => Ok(Some(lock)),
            Err(std::fs::TryLockError::WouldBlock) => Ok(None),
            Err(_) => Err("Could not lock Chief runs".into()),
        }
    }

    fn locked_run(&self) -> Result<fs::File, String> {
        self.try_run_lock()?.ok_or_else(|| "The Chief is already working".into())
    }

    pub fn view(&self) -> Value {
        let now = Zoned::now();
        self.view_at(&now).unwrap_or_else(|problem| json!({"on": false, "state": "error", "lastProblem": problem}))
    }

    fn view_at(&self, now: &Zoned) -> Result<Value, String> {
        let settings = self.settings()?;
        let state = self.state()?;
        let day = now.date().to_string();
        let (runs, cost) = state.usage(&day);
        let (slots, funds) = state.available(&settings, &day);
        let current_month = month(&day);
        let month_cost = state.runs.iter().filter(|r| month(&r.day) == current_month)
            .fold(state.monthly.get(current_month).copied().unwrap_or_default(), |cost, r| cost.saturating_add(r.cost));
        let month_runs = state.monthly_runs.get(current_month).copied().unwrap_or_default()
            + state.runs.iter().filter(|r| r.batch.is_empty() && month(&r.day) == current_month).count();
        let busy = state.runs.iter().any(|r| !r.finished) || state.learning.as_ref().is_some_and(|r| r.status == "running" && state.learning_job.is_some());
        let paying = key::read(&self.home);
        let status = if busy { "working" } else if !settings.on { "off" }
            else if millis(now) < state.rest_until { "resting" }
            else if slots == 0 || funds == 0 || micros(settings.run_dollars) == 0 { "limited" }
            else if watch::quiet(&settings, now) { "quiet" } else { "watching" };
        let sites: Vec<Value> = settings.sites.iter().map(|s| {
            let health = state.sites.get(&s.id()).cloned().unwrap_or_default();
            json!({ "project": s.project, "url": s.url, "about": s.about, "state": health.state, "checkedAt": health.checked_at })
        }).collect();
        Ok(json!({
            "on": settings.on, "state": status, "brief": state.brief,
            "suggestions": state.suggestions, "notesToCheck": state.notes, "findingsCount": state.findings.len(),
            "sites": sites, "runsToday": runs, "dollarsToday": dollars(cost), "dailyRuns": settings.daily_runs,
            "dailyDollars": settings.daily_dollars, "runDollars": settings.run_dollars,
            "dollarsThisMonth": dollars(month_cost), "runsThisMonth": month_runs, "whoPays": if matches!(paying, Ok(Some(_))) { "key" } else { "plan" },
            "lastProblem": paying.err().as_deref().unwrap_or(&state.last_problem), "nextWake": watch::next_wake(&settings, &state, now),
            "nextBrief": watch::next_brief(&settings, &state, now),
            "learning": state.learning, "learningQueued": state.learning_job.as_ref().map(|job| &job.id),
            "lastAsk": state.recent_asks.first().unwrap_or(&state.last_ask), "recentAsks": state.recent_asks,
        }))
    }

    pub fn observe(&self, picture: &Picture) -> Result<(), String> {
        let settings = self.settings()?;
        let now = Zoned::now();
        if picture.at != 0 { store::save_in(&self.home, PICTURE, picture)?; }
        if !settings.on {
            if self.state()?.pruning_due(millis(&now)) {
                self.change(|state| { state.prune(millis(&now)); Ok(()) })?;
            }
            return self.write_diary();
        }
        self.change(|state| {
            watch::observe(state, &settings, picture, &now);
            state.prune(millis(&now));
            Ok(())
        })?;
        self.write_diary()
    }

    pub fn seed_role(&self) {
        if let Err(problem) = brain::seed_role(&self.home) { self.report_problem(&problem); }
    }

    pub fn probe(&self) -> Result<(), String> { sites::probe(self, &Zoned::now()) }

    pub fn work(&self) -> Result<(), String> {
        let Some(lock) = self.try_run_lock()? else { return Ok(()) };
        let runner = |home: &Path, call: agents::ChiefCall<'_>| agents::chief_guarded(home, call, &lock);
        let settings = self.settings()?;
        if !settings.on && self.state()?.learning_job.is_none() { return Ok(()); }
        let picture = store::read_in(&self.home, PICTURE)?;
        let now = Zoned::now();
        self.recover(&now)?;
        let state = self.state()?;
        if let Some(job) = state.learning_job && millis(&now) >= state.rest_until {
            return learn::run(self, &picture, job, &runner);
        }
        self.wake(&picture, &Zoned::now, false, &runner).map(|_| ())
    }

    pub fn report_problem(&self, problem: &str) {
        if self.state().is_ok_and(|state| state.last_problem != problem) {
            let _ = self.change(|state| { state.last_problem = limited(&learn::redact(problem), 350); Ok(()) });
        }
    }

    fn recover(&self, now: &Zoned) -> Result<(), String> {
        if self.state()?.runs.iter().any(|r| !r.finished) {
            self.change(|state| { state.recover_runs(millis(now)); Ok(()) })?;
        }
        Ok(())
    }

    fn begin(&self, now: &Zoned, kind: &str, batch: &str, cap: u64,
             prepare: impl FnOnce(&mut State) -> Result<(), String>) -> Result<Run, String> {
        let settings = self.settings()?;
        self.change(|state| {
            let at = millis(now);
            let day = now.date().to_string();
            state.prune(at);
            if at < state.rest_until { return Err("The Chief is waiting after a failed run".into()); }
            let mut cost = micros(settings.run_dollars).min(cap);
            if batch.is_empty() {
                let (slots, funds) = state.available(&settings, &day);
                if slots == 0 { return Err("The daily run limit has been reached".into()); }
                cost = cost.min(funds);
            } else {
                let spent = state.runs.iter().filter(|r| r.batch == batch)
                    .fold(0u64, |total, r| total.saturating_add(r.cost));
                cost = cost.min(cap.saturating_sub(spent));
            }
            if cost == 0 { return Err("The Chief's budget has been reached".into()); }
            prepare(state)?;
            let run = Run { id: random_hex(12), at, day, kind: kind.into(), cost, batch: batch.into(), finished: false };
            state.runs.push(run.clone());
            if batch.is_empty() { state.last_run = at; }
            Ok(run)
        })
    }

    fn finish(&self, run: &Run, cost: Option<f64>, failed: Option<&str>, now: &Zoned,
              apply: impl FnOnce(&mut State)) -> Result<(), String> {
        self.change(|state| {
            let record = state.runs.iter_mut().find(|r| r.id == run.id).ok_or("The run is missing from the ledger")?;
            record.cost = cost.filter(|c| c.is_finite() && *c >= 0.0)
                .map_or(run.cost, |c| (c * DOLLAR).ceil() as u64);
            record.finished = true;
            state.last_problem = failed.unwrap_or_default().into();
            if failed.is_some() { state.rest_until = millis(now).saturating_add(REST); } else { apply(state); }
            Ok(())
        })
    }

    fn repeat(state: &State, request: &str) -> Result<Option<Value>, String> {
        if request.is_empty() || request.len() > 128 || !request.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_')) {
            return Err("Give the request an id".into());
        }
        Ok(state.receipts.get(&digest(&[request])).cloned())
    }

    fn receipt(state: &mut State, request: &str, reply: Value) -> Value {
        let key = digest(&[request]);
        state.receipt_at.insert(key.clone(), crate::now_ms());
        state.receipts.insert(key, reply.clone());
        reply
    }
}

fn digest(parts: &[&str]) -> String {
    let mut hash = Sha256::new();
    for s in parts { hash.update(s.len().to_be_bytes()); hash.update(s); }
    format!("{:x}", hash.finalize())
}

fn month(day: &str) -> &str { day.rsplit_once('-').map_or(day, |(month, _)| month) }

fn limited(text: &str, n: usize) -> String { text.trim().chars().take(n).collect() }
fn millis(at: &Zoned) -> u64 { at.timestamp().as_millisecond().max(0) as u64 }
fn micros(dollars: f64) -> u64 { (dollars * DOLLAR).floor() as u64 }
fn dollars(micros: u64) -> f64 { micros as f64 / DOLLAR }

type Runner<'a> = dyn Fn(&Path, agents::ChiefCall<'_>) -> agents::ChiefReply + 'a;
