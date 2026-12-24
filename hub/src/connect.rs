//! Asks the user, in T3 Code itself, to let Oriv Board in (OAuth with PKCE).

use crate::{now_ms, random_hex, store::{self, T3Access}, t3};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD as B64};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

const CALLBACK: &str = "http://127.0.0.1:47600/callback";
const SCOPE: &str = "orchestration:read orchestration:operate";

pub fn run(base: &str) -> Result<(), String> {
    let base = base.trim_end_matches('/').trim_end_matches("/mcp");
    let http = t3::http(30);
    let registered = post(&http, &format!("{base}/oauth/mcp/register"), &json!({
        "client_name": "Oriv Board", "redirect_uris": [CALLBACK], "token_endpoint_auth_method": "none",
        "grant_types": ["authorization_code"], "response_types": ["code"],
    }))?;
    let client = registered["client_id"].as_str().ok_or("T3 Code did not register Oriv Board")?;
    let (verifier, state) = (random_hex(32), random_hex(16));
    let challenge = B64.encode(Sha256::digest(verifier.as_bytes()));
    let resource = format!("{base}/mcp");
    let query = [
        ("response_type", "code"), ("client_id", client), ("redirect_uri", CALLBACK),
        ("code_challenge", &challenge), ("code_challenge_method", "S256"),
        ("scope", SCOPE), ("state", &state), ("resource", &resource),
    ];
    let server = tiny_http::Server::http("127.0.0.1:47600").map_err(|e| e.to_string())?;
    println!("Open this address on this computer and choose Approve:\n\n{base}/oauth/mcp/authorize?{}\n", form(&query));

    for request in server.incoming_requests() {
        let url = request.url().to_owned();
        let Some(answer) = url.strip_prefix("/callback?") else {
            let _ = request.respond(tiny_http::Response::empty(404));
            continue;
        };
        let get = |name: &str| {
            answer.split('&').filter_map(|p| p.split_once('=')).find(|(k, _)| *k == name).map(|(_, v)| decode(v))
        };
        if get("state").as_deref() != Some(state.as_str()) {
            let _ = request.respond(tiny_http::Response::empty(400));
            continue;
        }
        let result = match get("code") {
            None => Err("T3 Code did not approve Oriv Board".to_owned()),
            Some(code) => post_form(&http, &format!("{base}/oauth/mcp/token"), &[
                ("grant_type", "authorization_code"), ("code", &code), ("redirect_uri", CALLBACK),
                ("client_id", client), ("code_verifier", &verifier), ("resource", &resource),
            ])
            .and_then(|reply| {
                let token = reply["access_token"].as_str().ok_or("T3 Code sent no access")?.to_owned();
                let expires_at = reply["expires_in"].as_u64().map_or(0, |s| now_ms() + s * 1000);
                store::save("t3.json", &T3Access { url: resource.clone(), token, expires_at })
            }),
        };
        let text = if result.is_ok() { "Oriv Board is connected. You can close this tab." } else { "Oriv Board was not connected." };
        let _ = request.respond(tiny_http::Response::from_string(text));
        return result.inspect(|()| println!("Connected to T3 Code."));
    }
    Err("Stopped waiting".into())
}

fn form(fields: &[(&str, &str)]) -> String {
    fields.iter().map(|(k, v)| format!("{k}={}", encode(v))).collect::<Vec<_>>().join("&")
}

fn post(http: &ureq::Agent, url: &str, body: &Value) -> Result<Value, String> {
    send(http, url, "application/json", body.to_string())
}

fn post_form(http: &ureq::Agent, url: &str, fields: &[(&str, &str)]) -> Result<Value, String> {
    send(http, url, "application/x-www-form-urlencoded", form(fields))
}

fn send(http: &ureq::Agent, url: &str, kind: &str, body: String) -> Result<Value, String> {
    let mut reply = http.post(url).header("Content-Type", kind).send(body).map_err(|e| e.to_string())?;
    let status = reply.status().as_u16();
    let text = reply.body_mut().read_to_string().map_err(|e| e.to_string())?;
    if status >= 400 {
        return Err(format!("T3 Code answered {status}"));
    }
    serde_json::from_str(&text).map_err(|e| e.to_string())
}

fn encode(text: &str) -> String {
    text.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => (b as char).to_string(),
            _ => format!("%{b:02X}"),
        })
        .collect()
}

pub fn decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let (mut out, mut i) = (Vec::with_capacity(bytes.len()), 0);
    while i < bytes.len() {
        let hex = (bytes[i] == b'%')
            .then(|| bytes.get(i + 1..i + 3))
            .flatten()
            .and_then(|h| std::str::from_utf8(h).ok())
            .and_then(|h| u8::from_str_radix(h, 16).ok());
        if let Some(byte) = hex {
            out.push(byte);
            i += 3;
        } else {
            out.push(if bytes[i] == b'+' { b' ' } else { bytes[i] });
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_and_decodes() {
        assert_eq!(encode("a b:/é"), "a%20b%3A%2F%C3%A9");
        assert_eq!(decode("a%20b%3A%2F%C3%A9+c%"), "a b:/é c%");
    }
}
