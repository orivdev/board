//! Oriv Layer: which heavy jobs run or wait on this machine, and how the day went.

use crate::{model::{Layer, LayerDay, LayerJob, LayerShare}, now_ms, start_of_today};
use serde_json::Value;
use std::{collections::BTreeMap, path::{Path, PathBuf}, process::Command};

pub fn program(configured: &str) -> Option<PathBuf> {
    if !configured.is_empty() {
        return Some(configured.into());
    }
    let home = PathBuf::from(std::env::var_os("HOME")?);
    [home.join(".local/bin/oriv-layer"), "/opt/homebrew/bin/oriv-layer".into(), "/usr/local/bin/oriv-layer".into()]
        .into_iter()
        .find(|p| p.is_file())
}

/// What every folder of a project on this machine is called: the project's own folder and its worktrees.
/// Reads small files that Git keeps; never runs Git.
pub fn folders<'a>(projects: impl Iterator<Item = (&'a str, &'a str)>) -> BTreeMap<String, String> {
    let mut out = BTreeMap::new();
    let last = |p: &Path| p.file_name().map(|n| n.to_string_lossy().into_owned());
    for (name, path) in projects {
        let path = Path::new(path);
        out.extend(last(path).map(|folder| (folder, name.to_owned())));
        for entry in std::fs::read_dir(path.join(".git/worktrees")).into_iter().flatten().flatten() {
            let Ok(link) = std::fs::read_to_string(entry.path().join("gitdir")) else { continue };
            // It names the .git file inside the worktree.
            out.extend(Path::new(link.trim()).parent().and_then(last).map(|folder| (folder, name.to_owned())));
        }
    }
    out
}

/// Says project names in place of folder names, and adds up the folders of one project.
pub fn name_projects(layer: &mut Layer, folders: &BTreeMap<String, String>) {
    for job in layer.jobs.iter_mut().chain(&mut layer.recent) {
        if let Some(name) = folders.get(&job.project) {
            job.project.clone_from(name);
        } else if job.project.starts_with("t3-") {
            // A worktree of a project the Board doesn't know; its folder name says nothing.
            job.project = "Other work".into();
        }
    }
    let mut shares: BTreeMap<String, LayerShare> = BTreeMap::new();
    for old in std::mem::take(&mut layer.today.by_project) {
        let name = folders.get(&old.project).map_or("Other work", String::as_str);
        let share = shares.entry(name.into()).or_insert_with(|| LayerShare { project: name.into(), ..Default::default() });
        share.jobs += old.jobs;
        share.ran_ms += old.ran_ms;
        share.waited_ms += old.waited_ms;
    }
    layer.today.by_project = shares.into_values().collect();
    layer.today.by_project.sort_by_key(|s| (s.project == "Other work", std::cmp::Reverse(s.ran_ms)));
    if let Some((job, folder)) = layer.today.longest_wait.rsplit_once(" in ") && let Some(name) = folders.get(folder) {
        layer.today.longest_wait = format!("{job} in {name}");
    }
}

pub fn read(configured: &str, machine: &str) -> Option<Layer> {
    let program = program(configured)?;
    let ask = |what: &str| -> Option<Value> {
        let out = Command::new(&program).args([what, "--json"]).output().ok()?;
        serde_json::from_slice(&out.stdout).ok()
    };
    Some(build(&ask("status")?, &ask("report").unwrap_or_default(), machine, now_ms(), start_of_today()))
}

/// What a heavy job is, for someone who doesn't type commands.
fn job_words(label: &str) -> String {
    let known = [
        ("go test", "Go tests"), ("go build", "Go build"), ("cargo test", "Rust tests"), ("cargo build", "Rust build"), ("cargo clippy", "Rust checks"),
        ("xcodebuild", "App build"), ("swift build", "Swift build"), ("swift test", "Swift tests"), ("tsc", "Type check"), ("vite", "Website build"), ("next build", "Website build"),
        ("vitest", "Website tests"), ("playwright", "Browser tests"), ("docker build", "Container build"),
    ];
    if let Some((_, words)) = known.iter().find(|(command, _)| label == *command || label.starts_with(&format!("{command} "))) {
        return (*words).into();
    }
    let name = label.rsplit('/').next().unwrap_or(label);
    [".sh", ".py", ".mjs", ".js", ".ts"].iter().find_map(|end| name.strip_suffix(end)).map_or(label.into(), |script| format!("Script \"{}\"", script.replace(['-', '_'], " ")))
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
                label: job_words(&text(&j["label"])),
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
        let (label, project) = (job_words(&text(&h["label"])), text(&h["project"]));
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
        outside: status["outside_the_queue"].as_array().into_iter().flatten().map(|o| job_words(&text(&o["label"]))).filter(|l| !l.is_empty()).collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn splits_running_and_waiting_and_counts_today_only() {
        let status = json!({ "slots": 1, "outside_the_queue": [{ "label": "go build" }], "host": { "usable_cpus": 4, "logical_cpus": 10 }, "jobs": [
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
        assert_eq!(layer.outside, ["Go build"]);
        assert_eq!(job_words("scripts/run-every.sh"), "Script \"run every\"");
        assert_eq!(job_words("make"), "make");
    }

    #[test]
    fn says_project_names_in_place_of_worktree_folders() {
        let root = std::env::temp_dir().join(format!("oriv-board-layer-{}", crate::random_hex(6)));
        let tree = root.join("shop/.git/worktrees/x");
        std::fs::create_dir_all(&tree).unwrap();
        std::fs::write(tree.join("gitdir"), "/work/t3-1a2b/.git\n").unwrap();
        let shop = root.join("shop");
        let folders = folders([("Shop", shop.to_str().unwrap())].into_iter());
        std::fs::remove_dir_all(&root).unwrap();
        let history = json!({ "history": [
            { "at_ms": 600, "label": "tsc", "project": "t3-1a2b", "waited_ms": 6_000, "ran_ms": 7 },
            { "at_ms": 610, "label": "tsc", "project": "shop", "ran_ms": 3 },
            { "at_ms": 620, "label": "tsc", "project": "elsewhere", "ran_ms": 50 },
        ]});
        let mut layer = build(&json!({}), &history, "m", 1000, 500);
        name_projects(&mut layer, &folders);
        let shares: Vec<_> = layer.today.by_project.iter().map(|s| (s.project.as_str(), s.jobs, s.ran_ms)).collect();
        assert_eq!(shares, [("Shop", 2, 10), ("Other work", 1, 50)]);
        assert_eq!(layer.today.longest_wait, "Type check in Shop");
    }
}
