//! Paired-device actions. Model responses never enter this path.

use super::{Chief, Delivery, Picture, Settings, State, brain, digest, key, learn, limited, millis, reading};
use crate::{hub::Hub, model::ThreadRef, store};
use jiff::Zoned;
use serde::Deserialize;
use serde_json::{Value, json};
use tiny_http::Method;

#[derive(Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct Action {
    request: String,
    revision: String,
    id: String,
    action: String,
    scope: String,
    kind: String,
    until: Option<String>,
    text: Option<String>,
    reason: String,
    question: String,
    folders: Vec<String>,
    cap: Option<f64>,
    estimate_id: String,
    key: String,
}

impl Action {
    fn note_fields<'a>(&'a self, note: &'a reading::Note) -> (&'a str, &'a str, &'a str, &'a str) {
        if self.action != "edit" { return (&note.text, &note.kind, &note.scope, &note.until); }
        let text = self.text.as_deref().unwrap_or(&note.text).trim();
        let kind = if self.kind.is_empty() { &note.kind } else { &self.kind };
        let scope = if self.scope.is_empty() { &note.scope } else { &self.scope };
        let until = self.until.as_deref().unwrap_or(&note.until);
        (text, kind, scope, until)
    }
}

pub fn route(hub: &Hub, method: &Method, path: &str, scope: &str, body: Value) -> Option<Result<Value, String>> {
    let chief = hub.chief();
    let handle = || {
        if method == &Method::Get {
            return match path {
                "/v1/chief/settings" => chief.settings().map(settings_json),
                "/v1/chief/brain" => chief.brain_list(scope, &hub.chief_picture()),
                "/v1/chief/history/scan" => learn::scan(),
                _ => Err("Unknown Chief request".into()),
            };
        }
        let command: Action = serde_json::from_value(body.clone()).map_err(|_| "The Chief request could not be read")?;
        match (method, path) {
            (Method::Put, "/v1/chief/settings") => chief.settings_action(&command.request, &body, &hub.chief_picture()),
            (Method::Put | Method::Delete, "/v1/chief/key") => chief.external_checked(&command.request, |_| {
                if method == &Method::Put && !key::valid(command.key.trim()) { return Err("Enter an Anthropic API key".into()); }
                Ok(())
            }, |_| {
                if method == &Method::Put { key::set(&chief.home, &command.key) } else { key::remove(&chief.home) }
            }),
            (Method::Post, "/v1/chief/ask") => chief.ask(&command, &Zoned::now()),
            (Method::Post, "/v1/chief/suggestion") => chief.decide(
                &command, &hub.chief_picture(), &Zoned::now(),
                |at, text, id| hub.send_chief(at, text, id),
                |project, title, id| hub.add_chief_task(project, id, title),
            ),
            (Method::Post, "/v1/chief/brain") => chief.edit_brain(&command, &hub.chief_picture()),
            (Method::Post, "/v1/chief/note") => chief.review_note(&command, &hub.chief_picture()),
            (Method::Post, "/v1/chief/history/estimate") => chief.estimate_learning(command),
            (Method::Post, "/v1/chief/history/learn") => chief.queue_learning(command),
            _ => Err("Unknown Chief request".into()),
        }
    };
    path.starts_with("/v1/chief/").then(handle)
}

fn settings_json(s: Settings) -> Value {
    json!({ "on": s.on, "briefAt": s.brief_at, "thinkAt": s.think_at, "dailyRuns": s.daily_runs,
        "dailyDollars": s.daily_dollars, "runDollars": s.run_dollars, "briefModel": s.brief_model,
        "checkModel": s.check_model, "webModel": s.web_model, "quiet": s.quiet, "sites": s.sites })
}

fn updated_settings(current: &Settings, body: &Value, picture: &Picture) -> Result<Settings, String> {
    let source = body.get("settings").unwrap_or(body);
    let mut updated = serde_json::to_value(current).map_err(|_| "Could not read the Chief settings")?;
    for (camel, snake) in [("on", "on"), ("briefAt", "brief_at"), ("thinkAt", "think_at"), ("dailyRuns", "daily_runs"),
        ("dailyDollars", "daily_dollars"), ("runDollars", "run_dollars"), ("briefModel", "brief_model"),
        ("checkModel", "check_model"), ("webModel", "web_model"), ("quiet", "quiet"), ("sites", "sites")] {
        if let Some(value) = source.get(camel).or_else(|| source.get(snake)) { updated[snake] = value.clone(); }
    }
    let new: Settings = serde_json::from_value(updated).map_err(|_| "Could not read the Chief settings")?;
    new.validate()?;
    if new.sites.iter().any(|s| picture.project(&s.project).is_none()
        && !current.sites.iter().any(|old| old.id() == s.id() && old.about == s.about)) {
        return Err("A site must belong to a project on the Board".into());
    }
    Ok(new)
}

fn owner_scope(scope: &str, picture: &Picture) -> bool {
    brain::known_scope(scope, picture)
        || scope.strip_prefix("diary/").is_some_and(|date| date.parse::<jiff::civil::Date>().is_ok())
}

impl Chief {
    fn external_checked(&self, request: &str, check: impl Fn(&State) -> Result<(), String>,
        apply: impl FnOnce(&mut State) -> Result<(), String>) -> Result<Value, String> {
        let previous = self.change(|state| {
            let receipt = Self::repeat(state, request)?;
            if receipt.is_none() {
                check(state)?;
                Self::receipt(state, request, json!({ "ok": false, "status": "mayHaveChanged" }));
            }
            Ok(receipt)
        })?;
        if let Some(previous) = previous { return Ok(previous); }
        let result = self.change(|state| {
            check(state)?;
            apply(state)?;
            Ok(Self::receipt(state, request, json!({ "ok": true })))
        });
        match result {
            Err(error) if error == super::CHANGED => {
                self.change(|state| { Self::receipt(state, request, json!({ "ok": false, "status": "refused", "reason": error })); Ok(()) })?;
                Err(error)
            }
            Err(error) => {
                let unclear = json!({ "ok": false, "status": "mayHaveChanged", "problem": error });
                let _ = self.change(|state| { Self::receipt(state, request, unclear.clone()); Ok(()) });
                Ok(unclear)
            }
            success => success,
        }
    }

    fn settings_action(&self, request: &str, body: &Value, picture: &Picture) -> Result<Value, String> {
        self.external_checked(request, |_| {
            let current: store::Config = store::read_in(&self.home, "config.json")?;
            updated_settings(&current.chief, body, picture).map(|_| ())
        }, |state| {
            let lock = store::lock_file(&self.home, "config.lock")?;
            lock.lock().map_err(|_| "Could not lock the Board settings")?;
            let mut config: store::Config = store::read_in(&self.home, "config.json")?;
            let new = updated_settings(&config.chief, body, picture)?;
            if new.on && !config.chief.on {
                brain::read_role(&self.home)?;
                state.enabled_at = 0;
                state.needs_since.clear();
                state.stalls.clear();
                state.machines.clear();
            }
            if !new.on { self.remove_picture()?; }
            config.chief = new;
            store::save_in(&self.home, "config.json", &config)
        })
    }

    fn ask(&self, command: &Action, now: &Zoned) -> Result<Value, String> {
        self.change(|state| {
            if let Some(old) = Self::repeat(state, &command.request)? { return Ok(old); }
            if !self.settings()?.on { return Err("Switch on the Chief before asking".into()); }
            if state.events.iter().filter(|e| e.kind == "ask").count() >= 20 { return Err("The Chief already has questions waiting".into()); }
            let text = command.text.as_deref().unwrap_or(&command.question);
            if !reading::valid_question(text) {
                return Err("Use one line and keep the question under 1,500 characters".into());
            }
            if learn::redact_lines(text).trim() == "[redacted]" {
                return Err("Remove private credentials from the question".into());
            }
            let id = format!("ask:{}", digest(&[&command.request]));
            state.event(id, millis(now), "ask", "", text);
            Ok(Self::receipt(state, &command.request, json!({ "ok": true, "status": "queued" })))
        })
    }

    fn decide(&self, command: &Action, picture: &Picture, now: &Zoned,
              send: impl FnOnce(&ThreadRef, &str, &str) -> Result<(), Delivery>,
              add: impl FnOnce(&str, &str, &str) -> Result<(), Delivery>) -> Result<Value, String> {
        let mut approved = None;
        let previous = self.change(|state| {
            if let Some(old) = Self::repeat(state, &command.request)? { return Ok(old); }
            let s = state.suggestions.iter_mut().find(|s| s.id == command.id).ok_or(super::CHANGED)?;
            super::check_revision(&command.revision, &s.revision())?;
            if s.status != "waiting" {
                let status = s.status.clone();
                return Ok(Self::receipt(state, &command.request, json!({ "status": status })));
            }
            let reasoning = limited(&learn::redact(&command.reason), 500).replace(['\r', '\n'], " ").replace("<!--", "").replace("-->", "");
            match command.action.as_str() {
                "decline" => {
                    s.status = "declined".into();
                    reading::suppress(&mut state.declined, &s.project, &s.title);
                }
                "approve" => {
                    let project = picture.project(&s.project).ok_or("This project is no longer on the Board")?;
                    let message = s.kind == "message";
                    if message && s.session.as_ref().is_none_or(|at| !project.sessions.iter().any(|session| session.at == *at)) {
                        s.decision_reason = "The suggested session is no longer in this project".into();
                        let reason = s.decision_reason.clone();
                        return Ok(Self::receipt(state, &command.request, json!({ "status": "waiting", "reason": reason })));
                    }
                    let text = command.text.as_deref().unwrap_or(if message { &s.text } else { &s.title });
                    if text.trim().is_empty() || text.chars().count() > if message { 2_000 } else { 300 } || learn::has_secret(text) {
                        return Err("Check the length and contents of the approval text".into());
                    }
                    if message { s.text = text.into(); } else { s.title = text.trim().into(); }
                    // Commit the claim before touching the thread or task. A lost reply
                    // cannot tell us whether the destination received the request.
                    s.status = if message { "mayHaveBeenSent" } else { "mayHaveBeenAdded" }.into();
                    approved = Some(s.clone());
                }
                _ => return Err("Choose approve or decline".into()),
            }
            s.decided_at = millis(now);
            s.decision_reason = reasoning.clone();
            let text = format!("{} {} — {}{}", if command.action == "approve" { "Approved" } else { "Declined" },
                s.project, s.title.replace(['\r', '\n'], " ").replace("<!--", "").replace("-->", ""), if reasoning.is_empty() { String::new() } else { format!(" — {reasoning}") });
            let status = s.status.clone();
            if state.diary.len() >= 300 { return Err("Could not save more diary entries until the Board can write the existing ones".into()); }
            state.diary.push(brain::Diary { id: digest(&[&s.id, &command.request])[..24].to_owned(), day: now.date().to_string(), text });
            Ok(Self::receipt(state, &command.request, json!({ "status": status })))
        })?;
        let result = if let Some(s) = approved {
            let delivered = if let Some(at) = s.session.as_ref().filter(|_| s.kind == "message") {
                send(at, &s.text, &format!("chief-{}", s.id))
            } else {
                add(&s.project, &s.title, &format!("chief-{}", s.id))
            };
            match delivered {
                Ok(()) => self.change(|state| {
                    let suggestion = state.suggestions.iter_mut().find(|one| one.id == s.id).ok_or("The suggestion is no longer available")?;
                    suggestion.status = "approved".into();
                    Ok(Self::receipt(state, &command.request, json!({ "status": "approved" })))
                }).unwrap_or_else(|_| previous.clone()),
                Err(Delivery::NotSent(reason)) => self.change(|state| {
                    let suggestion = state.suggestions.iter_mut().find(|one| one.id == s.id).ok_or("The suggestion is no longer available")?;
                    suggestion.status = "waiting".into();
                    suggestion.decided_at = 0;
                    suggestion.decision_reason.clone_from(&reason);
                    Ok(Self::receipt(state, &command.request, json!({ "status": "waiting", "reason": reason })))
                }).unwrap_or_else(|_| previous.clone()),
                Err(Delivery::Uncertain) => previous,
            }
        } else { previous };
        let _ = self.write_diary();
        Ok(result)
    }

    fn brain_list(&self, scope: &str, picture: &Picture) -> Result<Value, String> {
        let scopes = if scope.is_empty() {
            let mut scopes: Vec<_> = ["you", "lessons"].into_iter().chain(picture.projects.iter().map(|p| p.id.as_str())).map(str::to_owned).collect();
            scopes.extend(brain::diary_scopes(&self.home));
            scopes
        } else if owner_scope(scope, picture) { vec![scope.to_owned()] }
        else { return Err("No such brain section".into()); };
        let mut entries = Vec::new();
        for scope in &scopes { entries.extend(brain::entries(&self.home, scope)?); }
        let entries: Vec<_> = entries.into_iter().map(|entry| super::with_revision(&entry, entry.revision())).collect();
        Ok(json!({ "entries": entries, "scopes": scopes }))
    }

    fn edit_brain(&self, command: &Action, picture: &Picture) -> Result<Value, String> {
        self.external_checked(&command.request, |_| {
            if !owner_scope(&command.scope, picture) { return Err("No such brain section".into()); }
            if !matches!(command.action.as_str(), "add" | "edit" | "remove") { return Err("Choose add, edit or remove".into()); }
            if command.action != "remove" && !brain::valid_entry(command.text.as_deref().unwrap_or_default().trim(), &command.kind,
                    command.until.as_deref().unwrap_or_default()) {
                return Err("Give the note a kind, one line of text, and an optional expiry date".into());
            }
            if command.action == "add" { return Ok(()); }
            let entry = brain::entries(&self.home, &command.scope)?.into_iter().find(|e| e.id == command.id)
                .ok_or(super::CHANGED)?;
            super::check_revision(&command.revision, &entry.revision())
        }, |state| {
            let text = command.text.as_deref().unwrap_or_default().trim();
            let id = if command.action == "add" { format!("owner-{}", &digest(&[&command.request])[..24]) } else { command.id.clone() };
            let removed = if command.action == "remove" {
                brain::entries(&self.home, &command.scope)?.into_iter().find(|e| e.id == id)
            } else { None };
            brain::edit(&self.home, &command.action, brain::Entry { id, scope: command.scope.clone(), text: text.into(),
                kind: command.kind.clone(), from: "your edit in the Board".into(), at: Zoned::now().date().to_string(),
                until: command.until.clone().unwrap_or_default(), ..brain::Entry::default() })?;
            if let Some(entry) = removed {
                state.lesson_evidence.remove(&entry.id);
                reading::suppress(&mut state.removed_notes, &entry.scope, &entry.text);
            }
            Ok(())
        })
    }

    fn review_note(&self, command: &Action, picture: &Picture) -> Result<Value, String> {
        self.external_checked(&command.request, |state| {
            let note = state.notes.iter().find(|n| n.id == command.id).ok_or(super::CHANGED)?;
            super::check_revision(&command.revision, &note.revision())?;
            if !matches!(command.action.as_str(), "edit" | "keep" | "remove") { return Err("Choose keep, edit or remove".into()); }
            let (text, kind, scope, until) = command.note_fields(note);
            if command.action != "remove" && (!brain::known_scope(scope, picture) || !brain::valid_entry(text, kind, until)) {
                return Err("Choose a brain section, a kind and one line of text".into());
            }
            Ok(())
        }, |state| {
            let index = state.notes.iter().position(|n| n.id == command.id).ok_or(super::CHANGED)?;
            let note = &mut state.notes[index];
            let (text, kind, scope, until) = command.note_fields(note);
            match command.action.as_str() {
                "edit" => {
                    let preserve_repeat = kind == "lesson" && scope == note.scope && reading::similar(text, &note.text);
                    let updated = (text.into(), kind.into(), scope.into(), until.into());
                    (note.text, note.kind, note.scope, note.until) = updated;
                    if !preserve_repeat { note.repeats_entry = None; }
                    return Ok(());
                }
                "keep" => {
                    let kept = if let Some(saved) = note.repeats_entry.as_ref().filter(|_| kind == "lesson" && scope == note.scope) {
                        let saved_entry = brain::entries(&self.home, scope)?.into_iter().find(|e| e.id == *saved)
                            .ok_or("The saved lesson was removed. Edit or remove this candidate.")?;
                        if !reading::similar(&saved_entry.text, text) {
                            return Err("The saved lesson has changed. Edit or remove this candidate.".into());
                        }
                        brain::repeat(&self.home, scope, saved, &note.id)?;
                        saved.clone()
                    } else {
                        brain::edit(&self.home, "add", brain::Entry { id: note.id.clone(), scope: scope.into(),
                            kind: kind.into(), text: text.into(), from: note.from.clone(), at: Zoned::now().date().to_string(),
                            until: until.into(), ..brain::Entry::default() })?;
                        note.id.clone()
                    };
                    if kind == "lesson" { state.lesson_evidence.entry(kept).or_default().extend(note.evidence_keys.iter().cloned()); }
                }
                "remove" => { reading::suppress(&mut state.removed_notes, &note.scope, &note.text); }
                _ => return Err("Choose keep, edit or remove".into()),
            }
            state.notes.remove(index);
            Ok(())
        })
    }

    fn estimate_learning(&self, command: Action) -> Result<Value, String> {
        if let Some(old) = Self::repeat(&self.state()?, &command.request)? { return Ok(old); }
        let plan = learn::preview(self, learn::job(command.folders, command.cap)?)?;
        let answer = plan.view();
        self.change(|state| {
            if let Some(old) = Self::repeat(state, &command.request)? { return Ok(old); }
            state.learning_plans.retain(|p| p.valid_at(crate::now_ms()));
            if state.learning_plans.len() >= 16 { state.learning_plans.remove(0); }
            state.learning_plans.push(plan);
            Ok(Self::receipt(state, &command.request, answer))
        })
    }

    fn queue_learning(&self, command: Action) -> Result<Value, String> {
        self.change(|state| {
            if let Some(old) = Self::repeat(state, &command.request)? { return Ok(old); }
            if !self.settings()?.on { return Err("Switch on the Chief before learning".into()); }
            let index = state.learning_plans.iter().position(|p| p.id() == command.estimate_id && p.valid_at(crate::now_ms()))
                .ok_or("Get a learning estimate first")?;
            let plan = state.learning_plans.remove(index);
            let job = plan.start(state)?;
            Ok(Self::receipt(state, &command.request, json!({ "ok": true, "status": "queued", "id": job.id })))
        })
    }
}

#[cfg(test)]
mod tests;
