//! Oriv Layer: which heavy jobs run or wait on this machine, and how the day went.

use crate::{model::{Layer, LayerDay, LayerJob, LayerShare}, now_ms, start_of_today};
use serde_json::Value;
use std::{collections::BTreeMap, path::PathBuf, process::Command};

pub fn program(configured: &str) -> Option<PathBuf> {
    if !configured.is_empty() {
        return Some(configured.into());
    }
    let home = PathBuf::from(std::env::var_os("HOME")?);
    [home.join(".local/bin/oriv-layer"), "/opt/homebrew/bin/oriv-layer".into(), "/usr/local/bin/oriv-layer".into()]
        .into_iter()
        .find(|p| p.is_file())
}

pub fn read(configured: &str, machine: &str) -> Option<Layer> {
    let program = program(configured)?;
    let ask = |what: &str| -> Option<Value> {
        let out = Command::new(&program).args([what, "--json"]).output().ok()?;
        serde_json::from_slice(&out.stdout).ok()
    };
    Some(build(&ask("status")?, &ask("report").unwrap_or_default(), machine, now_ms(), start_of_today()))
}

fn build(status: &Value, report: &Value, machine: &str, now: u64, today: u64) -> Layer {
    let text = |v: &Value| v.as_str().unwrap_or_default().to_owned();
    let num = |v: &Value| v.as_u64().unwrap_or_default();
    let mut jobs: Vec<LayerJob> = status["jobs"]
        .as_array()
        .into_iter()
        .flatten()
        .map(|j| {
            let (queued, started) = (num(&j["queued_at_ms"]), j["started_at_ms"].as_u64());
            LayerJob {
                label: text(&j["label"]),
                project: text(&j["project"]),
                state: if started.is_some() { "running" } else { "waiting" }.into(),
                since: started.unwrap_or(queued),
                waited_ms: started.unwrap_or(now).saturating_sub(queued),
                ran_ms: started.map_or(0, |s| now.saturating_sub(s)),
                usual_ms: num(&j["typical_ms"]),
                ok: true,
            }
        })
        .collect();
    jobs.sort_by_key(|j| (j.state != "running", j.since));

    let mut day = LayerDay::default();
    let mut shares: BTreeMap<String, LayerShare> = BTreeMap::new();
    let mut recent = Vec::new();
    for h in report["history"].as_array().into_iter().flatten() {
        let (at, waited, ran) = (num(&h["at_ms"]), num(&h["waited_ms"]), num(&h["ran_ms"]));
        if at < today {
            continue;
        }
        let (label, project) = (text(&h["label"]), text(&h["project"]));
        day.jobs += 1;
        // Getting a turn takes a moment even when nobody is ahead; count only real waits.
        if waited >= 5_000 {
            day.waited += 1;
        }
        if waited > day.longest_wait_ms {
            day.longest_wait_ms = waited;
            day.longest_wait = format!("{label} in {project}");
        }
        let share = shares.entry(project.clone()).or_insert_with(|| LayerShare { project: project.clone(), ..Default::default() });
        share.jobs += 1;
        share.ran_ms += ran;
        share.waited_ms += waited;
        recent.push(LayerJob { label, project, state: "finished".into(), since: at, waited_ms: waited, ran_ms: ran, usual_ms: 0, ok: num(&h["exit_code"]) == 0 });
    }
    recent.sort_by_key(|j| std::cmp::Reverse(j.since));
    recent.truncate(20);
    day.by_project = shares.into_values().collect();
    day.by_project.sort_by_key(|s| std::cmp::Reverse(s.ran_ms));
    let host = &status["host"];
    let count = |v: &Value| u32::try_from(num(v)).unwrap_or_default();
    Layer {
        machine: machine.into(),
        slots: count(&status["slots"]),
        cores_usable: count(&host["usable_cpus"]),
        cores: count(&host["logical_cpus"]),
        jobs,
        today: day,
        recent,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn splits_running_and_waiting_and_counts_today_only() {
        let status = json!({ "slots": 1, "host": { "usable_cpus": 4, "logical_cpus": 10 }, "jobs": [
            { "label": "go test", "project": "b", "queued_at_ms": 900, "started_at_ms": null },
            { "label": "xcodebuild", "project": "a", "queued_at_ms": 100, "started_at_ms": 400, "typical_ms": 50 },
        ]});
        let report = json!({ "history": [
            { "at_ms": 10, "label": "old", "project": "a", "waited_ms": 99_000, "ran_ms": 1, "exit_code": 0 },
            { "at_ms": 600, "label": "tsc", "project": "a", "waited_ms": 6_000, "ran_ms": 7, "exit_code": 1 },
        ]});
        let layer = build(&status, &report, "m", 1000, 500);
        assert_eq!(layer.jobs[0].state, "running");
        assert_eq!((layer.jobs[0].waited_ms, layer.jobs[0].ran_ms), (300, 600));
        assert_eq!(layer.jobs[1].waited_ms, 100);
        assert_eq!((layer.today.jobs, layer.today.waited, layer.today.longest_wait_ms), (1, 1, 6_000));
        assert!(!layer.recent[0].ok);
        assert_eq!(layer.today.by_project.len(), 1);
    }
}
