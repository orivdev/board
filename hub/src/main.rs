mod agents;
mod api;
mod chief;
mod connect;
mod github;
mod hub;
mod layer;
mod model;
mod starter;
mod store;
mod tasks;
mod t3;

use std::sync::Arc;

const HELP: &str = "oriv-board - see and steer the projects your coding agents work on

USAGE:
  oriv-board connect <address>   Connect to T3 Code, for example http://127.0.0.1:3773
  oriv-board serve               Run the Board on this machine
  oriv-board pair                Show a one-time code for a Mac or iPhone
  oriv-board decisions           Print your usual choices, for people and agents to read
  oriv-board devices             List paired devices
  oriv-board forget <name>       Remove a paired device
  oriv-board key                 Store a Claude API key
  oriv-board brief               Run and print today's Chief brief
  oriv-board learn               Choose local history to review
  oriv-board --version

Files live in ~/.oriv-board. Settings go in ~/.oriv-board/config.json.";

fn main() {
    let arguments: Vec<String> = std::env::args().skip(1).collect();
    let words: Vec<&str> = arguments.iter().map(String::as_str).collect();
    if words == ["__chief-worker"] {
        agents::chief_worker();
        return;
    }
    let result = match words.as_slice() {
        ["connect", address] => connect::run(address),
        ["serve"] => api::serve(&Arc::new(hub::Hub::new())),
        [command @ ("key" | "brief" | "learn")] => chief::cli::run(command),
        ["pair"] => api::new_code().map(|code| println!("{code}\n\nEnter this code in Oriv Board. It works once, for 10 minutes.")),
        ["decisions"] => {
            println!("{}", starter::library_text(&hub::library()));
            Ok(())
        }
        ["devices"] => {
            for name in api::devices() {
                println!("{name}");
            }
            Ok(())
        }
        ["forget", name] => api::forget(name),
        ["--version" | "-V"] => {
            println!("oriv-board {}", env!("CARGO_PKG_VERSION"));
            Ok(())
        }
        _ => {
            println!("{HELP}");
            Ok(())
        }
    };
    if let Err(problem) = result {
        eprintln!("oriv-board: {problem}");
        std::process::exit(1);
    }
}

pub fn now_ms() -> u64 {
    u64::try_from(jiff::Timestamp::now().as_millisecond()).unwrap_or_default()
}

pub fn start_of_today() -> u64 {
    jiff::Zoned::now().start_of_day().ok().and_then(|z| u64::try_from(z.timestamp().as_millisecond()).ok()).unwrap_or_default()
}

pub fn random_hex(bytes: usize) -> String {
    let mut buffer = vec![0u8; bytes];
    getrandom::fill(&mut buffer).expect("the system has no random numbers");
    buffer.iter().map(|b| format!("{b:02x}")).collect()
}
