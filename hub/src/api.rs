//! What the Mac and iPhone apps talk to. Only paired devices get in.

use crate::{
    connect::decode,
    hub::Hub,
    model::{Library, NewProject, Settings, ThreadRef},
    now_ms, random_hex,
    store::{self, Agent},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, io::Read, sync::Arc};
use tiny_http::{Header, Method, Request, Response, Server};

const LARGEST: u64 = 1024 * 1024;

#[derive(Serialize, Deserialize, Default)]
#[serde(default)]
struct Pairing {
    code: String,
    until: u64,
    tries: u32,
}

/// Device names and the fingerprint of each one's key. The key itself is only on the device.
type Devices = BTreeMap<String, String>;

fn fingerprint(secret: &str) -> String {
    Sha256::digest(secret.as_bytes()).iter().map(|b| format!("{b:02x}")).collect()
}

/// Compares without stopping early, so timing gives nothing away.
fn same(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0, |d, (x, y)| d | (x ^ y)) == 0
}

/// Makes a one-time code. Only its fingerprint is kept.
pub fn new_code() -> Result<String, String> {
    // No letters or digits that look alike. 32 symbols, so each byte picks one evenly.
    const LETTERS: &[u8; 32] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    let mut bytes = [0u8; 8];
    getrandom::fill(&mut bytes).map_err(|e| e.to_string())?;
    let code: String = bytes.iter().map(|b| LETTERS[usize::from(*b) % 32] as char).collect();
    store::save("pairing.json", &Pairing { code: fingerprint(&code), until: now_ms() + 10 * 60 * 1000, tries: 0 })?;
    Ok(format!("{}-{}", &code[..4], &code[4..]))
}

pub fn devices() -> Vec<String> {
    store::load::<Devices>("devices.json").into_keys().collect()
}

pub fn forget(name: &str) -> Result<(), String> {
    let mut devices: Devices = store::load("devices.json");
    devices.remove(name).ok_or("No such device")?;
    store::save("devices.json", &devices)
}

fn join(code: &str, name: &str) -> Result<String, String> {
    let mut pairing: Pairing = store::load("pairing.json");
    let code: String = code.chars().filter(char::is_ascii_alphanumeric).collect::<String>().to_ascii_uppercase();
    if pairing.code.is_empty() || pairing.until < now_ms() || pairing.tries >= 5 {
        return Err("That code is used up or too old. Get a new one".into());
    }
    if !same(&fingerprint(&code), &pairing.code) {
        pairing.tries += 1;
        store::save("pairing.json", &pairing)?;
        return Err("That code is not right".into());
    }
    store::save("pairing.json", &Pairing::default())?;
    let mut devices: Devices = store::load("devices.json");
    let base: String = name.chars().filter(|c| !c.is_control()).take(60).collect();
    let base = if base.trim().is_empty() { "Device".to_owned() } else { base.trim().to_owned() };
    let name = (1..).map(|n| if n == 1 { base.clone() } else { format!("{base} {n}") }).find(|n| !devices.contains_key(n)).unwrap_or(base);
    let key = random_hex(32);
    devices.insert(name, fingerprint(&key));
    store::save("devices.json", &devices)?;
    Ok(key)
}

pub fn serve(hub: &Arc<Hub>) -> Result<(), String> {
    let address = hub.listen();
    let server = Arc::new(Server::http(&address).map_err(|e| format!("could not listen on {address}: {e}"))?);
    hub.start();
    println!("Oriv Board {} is running on http://{address}", env!("CARGO_PKG_VERSION"));
    let workers: Vec<_> = (0..8).map(|_| {
        let (server, hub) = (Arc::clone(&server), Arc::clone(hub));
        std::thread::spawn(move || while let Ok(request) = server.recv() { handle(&hub, request); })
    }).collect();
    for worker in workers { let _ = worker.join(); }
    Err("the server stopped".into())
}

fn handle(hub: &Arc<Hub>, mut request: Request) {
    let url = request.url().to_owned();
    let (path, query) = url.split_once('?').unwrap_or((&url, ""));
    let header = |name: &'static str| request.headers().iter().find(|h| h.field.equiv(name)).map(|h| h.value.as_str().to_owned());
    // Browsers send Origin; the apps never do. This keeps web pages out.
    let from_page = header("Origin").is_some();
    let via_relay = header("X-Oriv-Relay").is_some();
    let key = header("Authorization").and_then(|v| v.strip_prefix("Bearer ").map(fingerprint));
    let known = key.is_some_and(|k| store::load::<Devices>("devices.json").values().any(|d| same(d, &k)));
    let mut body = Vec::new();
    let too_large = request.as_reader().take(LARGEST + 1).read_to_end(&mut body).is_err() || body.len() as u64 > LARGEST;
    let method = request.method().clone();
    let answer_write = method == Method::Post && path == "/v1/answer";
    let chief_write = method != Method::Get && path.starts_with("/v1/chief/");
    let (status, mut reply) = if from_page {
        (403, json!({ "error": "Not from a web page" }))
    } else if too_large {
        (413, json!({ "error": "Too large" }))
    } else if !known && path != "/v1/pair" {
        (401, json!({ "error": "This device is not paired" }))
    } else if path == "/v1/chief/key" && via_relay {
        (403, json!({ "error": "Use a direct Mac connection to change the Claude key" }))
    } else {
        hub.look();
        let body = serde_json::from_slice(&body).unwrap_or(Value::Null);
        if answer_write {
            match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| answer(hub, body))) {
                Ok(reply) => reply,
                Err(_) => unclear_answer(),
            }
        } else { match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| route(hub, &method, path, query, body))) {
            Ok(Some(Ok(value))) => (200, value),
            Ok(Some(Err(error))) if chief_write && error == crate::chief::UNCERTAIN_WRITE =>
                (503, json!({ "error": error, "outcome": "unclear" })),
            Ok(Some(Err(error))) => (400, json!({ "error": error })),
            Ok(None) => (404, json!({ "error": "Not found" })),
            Err(_) => (500, json!({ "error": "Something went wrong" })),
        } }
    };
    if (chief_write || answer_write) && (400..500).contains(&status) { reply["outcome"] = json!("refused"); }
    let kind = Header::from_bytes("Content-Type", "application/json").expect("a valid header");
    let _ = request.respond(Response::from_string(reply.to_string()).with_status_code(status).with_header(kind));
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
struct Message {
    with: String,
    environment: String,
    thread: String,
    text: String,
    action: String,
    id: String,
    request: String,
    agent: Option<Agent>,
    fresh: bool,
    answers: Value,
    project: String,
    code: String,
    name: String,
}

fn unclear_answer() -> (u16, Value) {
    (503, json!({ "error": "The Board could not confirm the answer. Open the chat to check.", "outcome": "unclear" }))
}

fn answer(hub: &Hub, body: Value) -> (u16, Value) {
    let Ok(message) = serde_json::from_value::<Message>(body) else {
        return (400, json!({ "error": "The answer could not be read" }));
    };
    let at = ThreadRef { environment: message.environment, thread: message.thread };
    answer_reply(hub.answer(&at, &message.request, &message.answers))
}

fn answer_reply(result: Result<(), crate::chief::Delivery>) -> (u16, Value) {
    match result {
        Ok(()) => (200, json!({ "ok": true, "outcome": "done" })),
        Err(crate::chief::Delivery::NotSent(error)) => (400, json!({ "error": error })),
        Err(crate::chief::Delivery::Uncertain) => unclear_answer(),
    }
}

fn route(hub: &Arc<Hub>, method: &Method, path: &str, query: &str, body: Value) -> Option<Result<Value, String>> {
    let get = |name: &str| query.split('&').filter_map(|p| p.split_once('=')).find(|(k, _)| *k == name).map(|(_, v)| decode(v)).unwrap_or_default();
    fn read<T: serde::de::DeserializeOwned>(body: Value) -> Result<T, String> {
        serde_json::from_value(body).map_err(|e| format!("The request could not be read ({e})"))
    }
    fn data<T: Serialize>(value: Result<T, String>) -> Result<Value, String> {
        value.and_then(|v| serde_json::to_value(v).map_err(|e| e.to_string()))
    }
    if path.starts_with("/v1/chief/") {
        return crate::chief::actions::route(hub, method, path, &get("scope"), get("offset").parse().unwrap_or_default(), if body.is_null() { json!({ "request": get("request") }) } else { body });
    }
    let done = |result: Result<(), String>| result.map(|()| json!({ "ok": true }));
    Some(match (method, path) {
        (Method::Get, "/v1/snapshot") => data(Ok(hub.snapshot())),
        (Method::Get, "/v1/chat") => data(hub.chat(&get("with"))),
        (Method::Get, "/v1/thread") => data(hub.thread(&ThreadRef { environment: get("environment"), thread: get("thread") })),
        (Method::Get, "/v1/devices") => data(Ok(devices())),
        (Method::Put, "/v1/library") => done(read::<Library>(body).and_then(|l| store::save("library.json", &l))),
        (Method::Put, "/v1/settings") => done(read::<Settings>(body).and_then(|s| hub.change_settings(s))),
        (Method::Patch, "/v1/settings") => done(hub.patch_settings(body)),
        (Method::Post, "/v1/projects") => done(read::<NewProject>(body).and_then(|p| hub.new_project(p))),
        (Method::Post, _) => {
            let m: Message = match read(body) { Ok(m) => m, Err(e) => return Some(Err(e)) };
            let at = ThreadRef { environment: m.environment, thread: m.thread };
            match path {
                "/v1/pair" => join(&m.code, &m.name).map(|key| json!({ "key": key })),
                "/v1/code" => new_code().map(|code| json!({ "code": code })),
                "/v1/task" => done(hub.change_task(&m.project, &m.action, &m.id, &m.text)),
                "/v1/forget" => done(forget(&m.with)),
                "/v1/chat" => done(hub.say(&m.with, &m.text, &m.request, m.agent, m.fresh)),
                "/v1/thread" => done(hub.send(&at, &m.text, &m.request)),
                "/v1/summary" => done(hub.summarise(&m.project)),
                "/v1/design" => done(hub.read_design(&m.project)),
                _ => return None,
            }
        }
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn answer_delivery_reports_uncertainty_as_unavailable() {
        use crate::chief::Delivery;
        assert_eq!(answer_reply(Err(Delivery::Uncertain)), unclear_answer());
        assert_eq!(answer_reply(Err(Delivery::NotSent("closed".into()))).0, 400);
        assert_eq!(answer_reply(Ok(())).1["outcome"], "done");
    }

    #[test]
    fn compares_fingerprints() {
        assert!(same(&fingerprint("a"), &fingerprint("a")));
        assert!(!same(&fingerprint("a"), &fingerprint("b")));
        assert!(!same("", "a"));
    }
}
