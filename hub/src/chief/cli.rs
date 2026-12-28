//! Local owner commands. They share the same ledger and locks as paired-device requests.

use super::{Chief, PICTURE, agents, brain, key, learn, store, watch};
use jiff::Zoned;
use serde_json::Value;
use std::{io::{self, IsTerminal, Write}, process::{Command, Stdio}};

pub fn run(command: &str) -> Result<(), String> {
    let home = store::home();
    let chief = Chief::new(home.clone());
    match command {
        "key" => {
            let typed = read_key()?;
            key::set(&home, &typed)?;
            println!("Claude key saved.");
            Ok(())
        }
        "brief" => {
            let lock = chief.locked_run()?;
            let now = Zoned::now();
            chief.recover(&now)?;
            let picture = store::read_in(&home, PICTURE)?;
            brain::read_role(&home)?;
            let result = chief.wake(&picture, &Zoned::now, true, &|home, call| agents::chief_guarded(home, call, &lock))?;
            let written = result.ok_or("No new brief. Check for a recent Board picture, quiet hours, a failed run or today's existing brief.")?;
            println!("{}", serde_json::to_string_pretty(&written).map_err(|_| "Could not print the brief")?);
            let used = chief.view();
            eprintln!("Today's Chief use is {} runs and ${}.", used["runsToday"], used["dollarsToday"]);
            Ok(())
        }
        "learn" => learn(&chief),
        _ => Err("Unknown Chief command".into()),
    }
}

fn read_key() -> Result<String, String> {
    let stdin = io::stdin();
    let mut terminal = None;
    if stdin.is_terminal() {
        let mode = Command::new("stty").arg("-g").stdin(Stdio::inherit()).output()
            .map_err(|_| "Could not read the terminal settings")?;
        if !mode.status.success() { return Err("Could not read the terminal settings".into()); }
        let saved = String::from_utf8(mode.stdout).map_err(|_| "Could not read the terminal settings")?;
        terminal = Some(TerminalMode(saved.trim().into()));
        let quiet = Command::new("stty").arg("-echo").stdin(Stdio::inherit()).status()
            .map_err(|_| "Could not turn off terminal echo")?;
        if !quiet.success() { return Err("Could not turn off terminal echo".into()); }
        eprint!("Claude key: ");
        let _ = io::stderr().flush();
    }
    let mut key = String::new();
    let result = stdin.read_line(&mut key);
    drop(terminal);
    result.map_err(|_| "Could not read the Claude key")?;
    Ok(key)
}

struct TerminalMode(String);

impl Drop for TerminalMode {
    fn drop(&mut self) {
        let _ = Command::new("stty").arg(&self.0).stdin(Stdio::inherit()).status();
        eprintln!();
    }
}

fn learn(chief: &Chief) -> Result<(), String> {
    let scan = learn::scan()?;
    let groups = scan["folders"].as_array().ok_or("No history was found")?;
    let groups: Vec<_> = groups.iter().filter(|g| g["messages"].as_u64().unwrap_or_default() > 0).collect();
    if groups.is_empty() { return Err("No supported interactive history was found".into()); }
    for (i, folder) in groups.iter().enumerate() {
        println!("{}  {}  {}  ({} messages)", i + 1, folder["source"].as_str().unwrap_or_default(),
            folder["folder"].as_str().unwrap_or_default(), folder["messages"]);
    }
    eprint!("Choose folder numbers, separated by spaces: ");
    let _ = io::stderr().flush();
    let mut line = String::new();
    io::stdin().read_line(&mut line).map_err(|_| "Could not read the selection")?;
    let selected = line.split_whitespace().map(|word| {
        word.parse::<usize>().ok().and_then(|i| i.checked_sub(1)).and_then(|i| groups.get(i))
            .and_then(|g| g["id"].as_str()).map(str::to_owned).ok_or("Choose numbers from the list")
    }).collect::<Result<_, _>>()?;
    let job = learn::job(selected, None)?;
    let plan = learn::preview(chief, job)?;
    let estimate = plan.view();
    eprintln!("{} messages in {} parts. Estimated allowance up to ${}, with a ${} cap.",
        estimate["messages"], estimate["parts"], estimate["estimateDollars"], estimate["capDollars"]);
    eprint!("Start learning? [y/N] ");
    let _ = io::stderr().flush();
    line.clear();
    io::stdin().read_line(&mut line).map_err(|_| "Could not read the answer")?;
    if !line.trim().eq_ignore_ascii_case("y") { return Ok(()); }
    let lock = chief.locked_run()?;
    let now = Zoned::now();
    chief.recover(&now)?;
    let settings = chief.settings()?;
    if watch::quiet(&settings, &now) || super::millis(&now) < chief.state()?.rest_until {
        return Err("Learning can start after quiet hours and any wait after a failed run".into());
    }
    let picture = store::read_in(&chief.home, PICTURE)?;
    let job = chief.change(|state| plan.start(state))?;
    learn::run(chief, &picture, job, &|home, call| agents::chief_guarded(home, call, &lock))?;
    let report: Value = chief.view()["learning"].clone();
    println!("{}", serde_json::to_string_pretty(&report).map_err(|_| "Could not print the learning report")?);
    Ok(())
}
