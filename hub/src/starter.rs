//! Starting a project from saved choices, written where every coding agent looks.

use crate::model::{Decision, Fact, Library, NewProject, Stack};
use std::{fmt::Write, fs, path::Path};

pub const SETUP_FILE: &str = "docs/project-setup.md";

pub fn defaults() -> Library {
    let stack = |id: &str, name: &str, parts: &[(&str, &str)]| Stack {
        id: id.into(),
        name: name.into(),
        parts: parts.iter().map(|(n, v)| Fact { name: (*n).into(), value: (*v).into() }).collect(),
    };
    let decision = |id: &str, title: &str, text: &str, on: bool| Decision { id: id.into(), title: title.into(), text: text.into(), on };
    Library {
        stacks: vec![
            stack("apple", "Mac and iPhone app", &[("Language", "Swift 6"), ("Interface", "SwiftUI"), ("Project file", "XcodeGen"), ("Data", "SwiftData"), ("Tests", "Swift Testing")]),
            stack("web-go", "Web app with a Go server", &[("Web", "React, TypeScript, Vite"), ("Server", "Go"), ("Data", "PostgreSQL"), ("Runs in", "Docker"), ("Tests", "Vitest, Playwright, go test")]),
            stack("map", "Map app", &[("Web", "React, TypeScript, Vite"), ("Maps", "MapLibre"), ("Server", "Go"), ("Data", "PostGIS"), ("Runs in", "Docker")]),
            stack("rust", "Rust program", &[("Language", "Rust, 2024 edition"), ("Runs on", "macOS and Linux"), ("Tests", "cargo test, clippy")]),
            stack("site", "Website", &[("Web", "Astro, TypeScript"), ("Style", "Plain CSS with design tokens"), ("Tests", "Playwright")]),
        ],
        designs: vec![],
        decisions: vec![
            decision("plain", "Plain language", "Write everything people read in plain, short sentences with little jargon.", true),
            decision("tests", "Tests before done", "Add tests for new behaviour and run them. Say plainly if anything fails or was skipped.", true),
            decision("pr", "Small pull requests", "Work on a branch, keep each pull request to one change, and merge only when its checks pass.", true),
            decision("secrets", "No secrets in the code", "Never commit passwords, keys, tokens or personal details. Read them from the environment.", true),
            decision("ask", "Ask before it's hard to undo", "Ask first before deploying, deleting data, spending money or changing anything public.", true),
            decision("threads", "One thread for each piece of work", "Carry on in the thread that already has the work. Open another thread, helper or scheduled task only when the owner agrees.", true),
            decision("layer", "Take turns for heavy jobs", "Builds, full test runs and simulators go through Oriv Layer where it is installed (oriv-layer run -- <command>).", true),
            decision("access", "Works for everyone", "Support keyboard, screen readers, larger text, and light and dark appearance.", true),
            decision("mit", "Open source, MIT", "The project is open source under the MIT licence.", false),
        ],
    }
}

pub fn setup_text(new: &NewProject) -> String {
    let mut out = format!("# {}: project setup\n\nThese choices were made when the project was started in Oriv Board. Follow them unless the owner says otherwise, and update this file when one changes.\n", new.name.trim());
    if !new.goal.trim().is_empty() {
        let _ = write!(out, "\n## Goal\n\n{}\n", new.goal.trim());
    }
    if let Some(stack) = &new.stack {
        let _ = write!(out, "\n## Tech stack: {}\n\n", stack.name);
        for part in &stack.parts {
            let _ = writeln!(out, "- **{}:** {}", part.name, part.value);
        }
    }
    if let Some(saved) = &new.design {
        let _ = write!(out, "\n## Design system: {}\n\n{}\n", saved.name, saved.design.summary);
        if !saved.design.colors.is_empty() {
            out.push_str("\n| Colour | Value |\n| --- | --- |\n");
            for c in &saved.design.colors {
                let _ = writeln!(out, "| {} | `{}` |", c.name, c.hex);
            }
        }
        for (name, text) in [("Type", &saved.design.typography), ("Spacing and corners", &saved.design.spacing)] {
            if !text.is_empty() {
                let _ = write!(out, "\n**{name}:** {text}\n");
            }
        }
        if !saved.design.components.is_empty() {
            let _ = write!(out, "\n**Reusable parts:** {}\n", saved.design.components.join(", "));
        }
    }
    if !new.decisions.is_empty() {
        out.push_str("\n## How we work\n\n");
        for d in &new.decisions {
            let _ = writeln!(out, "- **{}.** {}", d.title, d.text);
        }
    }
    out
}

/// The whole library as text, for agents working on projects that weren't started here.
pub fn library_text(library: &Library) -> String {
    let mut out = "# The owner's usual choices\n\n## How they work\n\n".to_owned();
    for d in &library.decisions {
        let _ = writeln!(out, "- [{}] **{}.** {}", if d.on { "x" } else { " " }, d.title, d.text);
    }
    out.push_str("\n## Tech stacks\n\n");
    for s in &library.stacks {
        let parts: Vec<String> = s.parts.iter().map(|p| format!("{}: {}", p.name, p.value)).collect();
        let _ = writeln!(out, "- **{}:** {}", s.name, parts.join("; "));
    }
    if !library.designs.is_empty() {
        out.push_str("\n## Design systems\n\n");
    }
    for d in &library.designs {
        let colors: Vec<String> = d.design.colors.iter().map(|c| format!("{} {}", c.name, c.hex)).collect();
        let _ = writeln!(out, "- **{}:** {} {} {} {}", d.name, d.design.summary, d.design.typography, d.design.spacing, colors.join(", "));
    }
    out
}

const POINTER: &str = "Read docs/project-setup.md before starting. It holds this project's goal, tech stack, design system and working agreements.";

/// Writes the setup file, plus the files Claude Code, Codex and Antigravity read on their own.
/// Files that already exist are left alone.
pub fn write_files(root: &Path, text: &str) -> Result<(), String> {
    fs::create_dir_all(root.join("docs")).map_err(|e| e.to_string())?;
    let agents = format!("# Instructions for coding agents\n\n{POINTER}\n");
    for (path, body) in [(SETUP_FILE, text), ("AGENTS.md", agents.as_str()), ("CLAUDE.md", "@AGENTS.md\n"), ("GEMINI.md", agents.as_str())] {
        let file = root.join(path);
        if !file.exists() {
            fs::write(file, body).map_err(|e| e.to_string())?;
        }
    }
    Ok(())
}

/// The first message to the agent. When the project is on another machine, the agent writes the files.
pub fn first_message(new: &NewProject, text: &str, written: bool) -> String {
    let mut out = String::new();
    if written {
        out.push_str("Start by reading docs/project-setup.md. It holds the goal, tech stack, design system and working agreements for this new project.");
    } else {
        let _ = write!(out, "This is a new project. First save the text between the lines of === as docs/project-setup.md, exactly as it is. Then add AGENTS.md and GEMINI.md containing \"{POINTER}\", and CLAUDE.md containing \"@AGENTS.md\", unless those files exist. Follow the setup from then on.\n===\n{text}===");
    }
    out.push_str("\n\nCommit those files on the main branch, as the first commit. ");
    if new.start && !new.goal.trim().is_empty() {
        out.push_str("Then plan the first small version that meets the goal, and build it.");
    } else {
        out.push_str("Then stop and wait for instructions. Don't write any code yet.");
    }
    out
}

/// A folder name every system accepts.
pub fn slug(name: &str) -> String {
    let mut out = String::new();
    for c in name.trim().chars() {
        if c.is_ascii_alphanumeric() { out.push(c.to_ascii_lowercase()); } else if !out.is_empty() && !out.ends_with('-') { out.push('-'); }
    }
    out.trim_end_matches('-').chars().take(60).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn writes_once_and_keeps_existing_files() {
        let root = std::env::temp_dir().join(format!("oriv-board-test-{}", crate::random_hex(6)));
        fs::create_dir_all(&root).unwrap();
        fs::write(root.join("AGENTS.md"), "mine").unwrap();
        let library = defaults();
        let new = NewProject { name: "Demo".into(), goal: "Track trees".into(), stack: library.stacks.first().cloned(), decisions: library.decisions, ..Default::default() };
        write_files(&root, &setup_text(&new)).unwrap();
        let text = fs::read_to_string(root.join(SETUP_FILE)).unwrap();
        assert!(text.contains("Track trees") && text.contains("Swift 6") && text.contains("Tests before done"));
        assert_eq!(fs::read_to_string(root.join("AGENTS.md")).unwrap(), "mine");
        assert_eq!(fs::read_to_string(root.join("CLAUDE.md")).unwrap(), "@AGENTS.md\n");
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn waits_unless_told_to_start() {
        let mut new = NewProject { goal: "x".into(), ..Default::default() };
        assert!(first_message(&new, "T", true).contains("Don't write any code yet"));
        new.start = true;
        assert!(first_message(&new, "T\n", false).contains("===\nT\n==="));
        assert_eq!(slug("  My App: 2! "), "my-app-2");
    }
}
