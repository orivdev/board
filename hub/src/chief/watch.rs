//! Turns steady observations into one event per occurrence, without using an agent.

use super::{DAY, Event, MINUTE, Picture, Settings, State, digest, micros, millis};
use jiff::{Timestamp, Zoned, civil::{Date, DateTime, Time}};
use std::collections::BTreeSet;

const COLLECT: u64 = 10 * MINUTE;
const BETWEEN: u64 = 20 * MINUTE;

fn time(s: &str) -> Time { s.parse().unwrap_or_default() }

pub(super) fn quiet(settings: &Settings, now: &Zoned) -> bool {
    let [start, end] = settings.quiet.each_ref().map(|t| time(t));
    if start <= end { (start..end).contains(&now.time()) }
    else { now.time() >= start || now.time() < end }
}

fn local(date: Date, time: Time, zone: &jiff::tz::TimeZone) -> Option<u64> {
    zone.to_zoned(DateTime::from_parts(date, time)).ok().map(|z| millis(&z))
}

/// Intersect each local day's awake interval with the gap since work. Epoch time
/// counts actual hours when a day is shorter or longer at a clock change.
fn stalled(settings: &Settings, since: u64, now: &Zoned) -> bool {
    const THREE_HOURS: u64 = 180 * MINUTE;
    let until = millis(now);
    if until.saturating_sub(since) < THREE_HOURS { return false; }
    let [start, end] = settings.quiet.each_ref().map(|t| time(t));
    if start == end { return true; }
    let zone = now.time_zone();
    let mut date = now.date();
    let mut awake = 0;
    while let (Some(day), Ok(tomorrow)) = (local(date, Time::MIN, zone), date.tomorrow()) {
        let (Some(start_at), Some(end_at), Some(next_day)) =
            (local(date, start, zone), local(date, end, zone), local(tomorrow, Time::MIN, zone)) else { break };
        let overlap = |a: u64, b: u64| b.min(until).saturating_sub(a.max(since));
        awake += if start > end { overlap(end_at, start_at) }
            else { overlap(day, start_at) + overlap(end_at, next_day) };
        if awake >= THREE_HOURS { return true; }
        if day <= since { break; }
        let Ok(previous) = date.yesterday() else { break };
        date = previous;
    }
    false
}

pub(super) fn signature(picture: &Picture) -> String {
    let mut rows = Vec::new();
    for p in &picture.projects {
        rows.push(digest(&[&p.id, &p.state, &p.updated_at.to_string(), &p.name, &p.now]));
        if let Some(s) = &p.summary { rows.push(digest(&[&p.id, &s.goal, &s.status, &s.line])); }
        for s in &p.sessions {
            rows.push(digest(&[&p.id, &s.at.environment, &s.at.thread, &s.title, &s.state, &s.about, &s.updated_at.to_string()]));
        }
        for t in &p.tasks { rows.push(digest(&[&p.id, &t.id, &t.state, &t.title, &t.note, &t.at.to_string(), if t.you { "owner" } else { "" }])); }
        for s in &p.shipped { rows.push(digest(&[&p.id, &s.url, &s.at.to_string(), &s.kind, &s.title])); }
    }
    for n in &picture.needs { rows.push(digest(&[&n.id, &n.title, &n.detail])); }
    for m in &picture.machines { rows.push(digest(&[&m.environment, &m.state])); }
    rows.sort_unstable();
    digest(&[&rows.concat()])
}

pub(super) fn observe(state: &mut State, settings: &Settings, picture: &Picture, now: &Zoned) {
    let at = millis(now);
    let day = now.date().to_string();
    state.events.retain(|e| !matches!(e.kind.as_str(), "brief" | "think") || e.key.starts_with(&format!("{}:{day}", e.kind)));
    if state.can_brief(&day) && now.time() >= time(&settings.brief_at) {
        state.event(format!("brief:{day}"), at, "brief", "", "Today's brief is due");
    }
    if picture.at == 0 { return; }
    // Start from what is visible now. Old completed and failed work is context.
    if state.enabled_at == 0 {
        state.enabled_at = at;
        state.last_picture = signature(picture);
    }
    let changed = state.last_picture != signature(picture);
    let slots: BTreeSet<_> = settings.think_at.iter().filter(|t| time(t) <= now.time()).collect();
    for slot in &slots {
        let key = format!("think:{day}:{slot}");
        if changed && Some(slot) == slots.last() {
            state.event(key, at, "think", "", "Scheduled review is due");
        } else if state.seen.insert(key.clone()) {
            state.seen_at.insert(key, at);
        }
    }
    if !changed { state.events.retain(|e| e.kind != "think"); }
    let mut present = BTreeSet::new();
    let mut active_seen = BTreeSet::new();
    for need in picture.needs.iter().filter(|n| matches!(n.kind.as_str(), "task" | "reply" | "question" | "connection")) {
        let id = digest(&[&need.project, &need.id]);
        present.insert(id.clone());
        let dated = need_date(need, picture).filter(|&t| (state.enabled_at..=at).contains(&t)).unwrap_or(at);
        let since = *state.needs_since.entry(id.clone()).or_insert(dated);
        if at.saturating_sub(since) >= 240 * MINUTE {
            let key = format!("need:{id}:{since}");
            active_seen.insert(key.clone());
            state.event(key, at, "need", &need.project, &format!("Still needs you: {}. {}", need.title, need.detail));
        }
    }
    state.needs_since.retain(|id, _| present.contains(id));

    let mut eligible = BTreeSet::new();
    for p in &picture.projects {
        let observed_since = state.enabled_at;
        for session in p.sessions.iter().filter(|s| s.state == "failed" && s.updated_at > observed_since) {
            let id = digest(&[&session.at.environment, &session.at.thread, &session.updated_at.to_string()]);
            let key = format!("failed:{id}");
            active_seen.insert(key.clone());
            state.event(key, at, "failed", &p.id, &format!("Session failed: {}", session.title));
        }
        for release in p.shipped.iter().filter(|s| s.kind == "release" && s.at > observed_since) {
            let version = if release.url.is_empty() { &release.title } else { &release.url };
            let id = digest(&[&p.id, version, &release.at.to_string()]);
            let key = format!("release:{id}");
            active_seen.insert(key.clone());
            state.event(key, at, "release", &p.id, &format!("Release shipped: {}", release.title));
        }
        let active = p.sessions.iter().any(|s| s.state == "running");
        let outstanding = p.tasks.iter().any(|t| matches!(t.state.as_str(), "doing" | "next"));
        if outstanding {
            eligible.insert(p.id.clone());
            let observed = state.stalls.entry(p.id.clone()).or_insert(at);
            *observed = (*observed).max(p.updated_at);
            if active { *observed = at; }
            let since = *observed;
            if !active && stalled(settings, since, now) {
                let key = format!("stall:{}:{since}", digest(&[&p.id]));
                active_seen.insert(key.clone());
                state.event(key, at, "stalled", &p.id, "No session has worked for three hours outside quiet time");
            }
        }
    }
    state.stalls.retain(|id, _| eligible.contains(id));
    state.events.retain(|e| e.kind != "stalled" || eligible.contains(&e.project));
    state.active_seen = active_seen;
    state.machines.retain(|id, _| picture.machines.iter().any(|machine| machine.environment == *id));
    for machine in &picture.machines {
        let previous = state.machines.insert(machine.environment.clone(), machine.state.clone());
        if previous.is_some_and(|p| p != machine.state) && matches!(machine.state.as_str(), "low" | "away") {
            state.event(format!("machine:{}:{at}", digest(&[&machine.environment, &machine.state])),
                at, "machine", "", &format!("{}: {}", machine.name, if machine.state == "away" { "not answering" } else { "low on space" }));
        }
    }
}

pub(super) enum Wake {
    Ask,
    Brief,
    Think,
    Check,
}

pub(super) fn due(settings: &Settings, state: &State, now: &Zoned, manual_brief: bool) -> Option<Wake> {
    let at = millis(now);
    if state.rest(at) > at { return None; }
    if !manual_brief && state.events.iter().any(|e| e.kind == "ask") { return Some(Wake::Ask); }
    if quiet(settings, now) { return None; }
    let day = now.date().to_string();
    if state.can_brief(&day) && (manual_brief || now.time() >= time(&settings.brief_at)) {
        return Some(Wake::Brief);
    }
    if manual_brief || state.last_run <= at && state.last_run.saturating_add(BETWEEN) > at { return None; }
    let settled = |e: &Event| e.at.saturating_add(COLLECT) <= at;
    if state.events.iter().any(|e| e.kind == "think" && e.key.starts_with(&format!("think:{day}:")) && settled(e)) {
        Some(Wake::Think)
    } else if state.events.iter().any(|e| !matches!(e.kind.as_str(), "brief" | "think") && settled(e)) {
        Some(Wake::Check)
    } else { None }
}

pub(super) fn next_brief(settings: &Settings, state: &State, now: &Zoned) -> Option<u64> {
    if !settings.on || settings.daily_runs == 0 || micros(settings.daily_dollars.min(settings.run_dollars)) == 0 { return None; }
    let zone = now.time_zone();
    let earliest = millis(now).max(state.rest(millis(now)));
    let mut date = zone.to_datetime(Timestamp::from_millisecond(earliest.try_into().ok()?).ok()?).date();
    let today = now.date();
    let (slots, funds) = state.available(settings, &today.to_string());
    for _ in 0..3 {
        if state.can_brief(&date.to_string()) && (date != today || (slots > 0 && funds > 0)) {
            let next = local(date, time(&settings.brief_at), zone)?.max(earliest);
            let allowed = leave_quiet(settings, next, zone)?;
            let stamp = Timestamp::from_millisecond(allowed.try_into().ok()?).ok()?;
            if zone.to_datetime(stamp).date() == date { return Some(allowed); }
        }
        date = date.tomorrow().ok()?;
    }
    None
}

pub(super) fn next_wake(settings: &Settings, state: &State, now: &Zoned) -> Option<u64> {
    if !settings.on || settings.daily_runs == 0 || micros(settings.daily_dollars.min(settings.run_dollars)) == 0 { return None; }
    let at = millis(now);
    let day = now.date();
    let tomorrow = day.tomorrow().ok()?;
    let zone = now.time_zone();
    let (slots, funds) = state.available(settings, &day.to_string());
    let mut earliest = at.max(state.rest(at));
    if slots == 0 || funds == 0 { earliest = earliest.max(local(tomorrow, Time::MIN, zone)?); }
    if state.events.iter().any(|e| e.kind == "ask") { return Some(earliest); }
    let brief_date = if !state.can_brief(&day.to_string()) { tomorrow } else { day };
    let brief = local(brief_date, time(&settings.brief_at), zone)?;
    let between = if state.last_run <= at { state.last_run.saturating_add(BETWEEN) } else { at };
    let change = state.events.iter().filter(|e| !matches!(e.kind.as_str(), "brief" | "ask"))
        .map(|e| e.at.saturating_add(COLLECT).max(between)).min();
    let next = brief.min(change.unwrap_or(u64::MAX)).max(earliest);
    leave_quiet(settings, next, zone)
}

fn leave_quiet(settings: &Settings, next: u64, zone: &jiff::tz::TimeZone) -> Option<u64> {
    let next_z = Timestamp::from_millisecond(next.try_into().ok()?).ok()?.to_zoned(zone.clone());
    if !quiet(settings, &next_z) { return Some(next); }
    let [start, end] = settings.quiet.each_ref().map(|t| time(t));
    let date = if start > end && next_z.time() >= start { next_z.date().tomorrow().ok()? } else { next_z.date() };
    local(date, end, zone).map(|end| end.max(next))
}

pub(super) fn need_date(need: &crate::model::Need, picture: &Picture) -> Option<u64> {
    let project = picture.project(&need.project)?;
    let at = if let Some(id) = need.id.strip_prefix("task:") {
        project.tasks.iter().find(|task| task.id == id)?.at
    } else {
        project.sessions.iter().find(|s| need.thread.as_ref() == Some(&s.at))?.updated_at
    };
    (at != 0).then_some(at)
}

pub(super) fn age(now: u64, since: u64) -> String {
    if since == 0 { return "age unknown".into(); }
    let mins = now.saturating_sub(since) / MINUTE;
    if mins >= 24 * 60 { format!("{} days", mins / (DAY / MINUTE)) }
    else if mins >= 60 { format!("{} hours", mins / 60) }
    else { format!("{mins} minutes") }
}
