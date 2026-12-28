//! T3 Code, through the MCP connection it offers to outside programs.

use crate::store::T3Access;
use serde_json::{Value, json};
use std::{sync::Mutex, time::Duration};

pub struct T3 {
    access: T3Access,
    http: ureq::Agent,
    session: Mutex<Option<String>>,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Error {
    /// T3 Code no longer accepts our access; the user has to approve it again.
    NotConnected,
    Other(String),
    Refused(String),
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotConnected => write!(f, "T3 Code needs to be connected again"),
            Self::Other(text) | Self::Refused(text) => write!(f, "{text}"),
        }
    }
}

impl Error {
    pub fn refused_delivery(&self) -> bool {
        matches!(self, Self::NotConnected | Self::Refused(_))
            || matches!(self, Self::Other(text) if text == "HTTP 404 from T3 Code")
    }
}

impl From<Error> for String {
    fn from(error: Error) -> Self {
        error.to_string()
    }
}

pub fn http(seconds: u64) -> ureq::Agent {
    ureq::Agent::config_builder()
        .timeout_global(Some(Duration::from_secs(seconds)))
        .http_status_as_error(false)
        .build()
        .into()
}

impl T3 {
    pub fn new(access: T3Access) -> Self {
        Self { access, http: http(60), session: Mutex::new(None) }
    }

    /// Calls one T3 Code tool and returns its result as data.
    pub fn call(&self, tool: &str, arguments: Value) -> Result<Value, Error> {
        self.call_tool(tool, arguments, true)
    }

    /// An uncertain delivery remains uncertain, even after a session or HTTP error.
    pub fn call_once(&self, tool: &str, arguments: Value) -> Result<Value, Error> {
        self.call_tool(tool, arguments, false)
    }

    fn call_tool(&self, tool: &str, arguments: Value, retry: bool) -> Result<Value, Error> {
        if self.access.token.is_empty() {
            return Err(Error::NotConnected);
        }
        let needs_session = self.session.lock().unwrap().is_none();
        if needs_session && let Err(error) = self.open() {
            if retry || matches!(error, Error::NotConnected | Error::Refused(_)) { return Err(error); }
            return Err(Error::Refused("Could not open a session with T3 Code".into()));
        }
        let params = json!({ "name": tool, "arguments": arguments });
        let reply = match self.post("tools/call", &params, Some(2), retry) {
            Err(Error::Other(text)) if !retry && text == "HTTP 404 from T3 Code" => {
                // The next owner-approved attempt must initialize a fresh session.
                *self.session.lock().unwrap() = None;
                return Err(Error::Other(text));
            }
            // The server restarted and forgot our session: open a new one, once. The request never
            // reached a tool, so sending it again is safe.
            Err(Error::Other(text)) if retry && text.starts_with("HTTP 404") => {
                self.open()?;
                self.post("tools/call", &params, Some(2), retry)?
            }
            other => other?,
        };
        read_result(tool, &reply)
    }

    fn open(&self) -> Result<(), Error> {
        *self.session.lock().unwrap() = None;
        self.post(
            "initialize",
            &json!({ "protocolVersion": "2025-06-18", "capabilities": {},
                     "clientInfo": { "name": "oriv-board", "version": env!("CARGO_PKG_VERSION") } }),
            Some(1),
            true,
        )?;
        let mut session = self.session.lock().unwrap();
        if session.is_none() {
            *session = Some(String::new());
        }
        drop(session);
        if let Err(error) = self.post("notifications/initialized", &json!({}), None, true) {
            *self.session.lock().unwrap() = None;
            return Err(error);
        }
        Ok(())
    }

    fn post(&self, method: &str, params: &Value, id: Option<u32>, redirects: bool) -> Result<Value, Error> {
        let mut body = json!({ "jsonrpc": "2.0", "method": method, "params": params });
        if let Some(id) = id {
            body["id"] = id.into();
        }
        let mut request = self
            .http
            .post(&self.access.url)
            .header("Authorization", format!("Bearer {}", self.access.token))
            .header("Content-Type", "application/json")
            .header("Accept", "application/json, text/event-stream");
        let session = self.session.lock().unwrap().clone().filter(|s| !s.is_empty());
        if let Some(session) = session {
            request = request.header("Mcp-Session-Id", session);
        }
        if !redirects { request = request.config().max_redirects(0).build(); }
        let mut reply = request
            .send(body.to_string())
            .map_err(|e| match &e {
                ureq::Error::ConnectionFailed | ureq::Error::HostNotFound => {
                    Error::Refused("Could not connect to T3 Code".into())
                }
                ureq::Error::Io(error) if matches!(error.kind(), std::io::ErrorKind::ConnectionRefused
                    | std::io::ErrorKind::NetworkUnreachable | std::io::ErrorKind::HostUnreachable) => {
                    Error::Refused("Could not connect to T3 Code".into())
                }
                _ => Error::Other(format!("T3 Code did not answer ({e})")),
            })?;
        if let Some(value) = reply.headers().get("Mcp-Session-Id").and_then(|v| v.to_str().ok()) {
            *self.session.lock().unwrap() = Some(value.to_owned());
        }
        let status = reply.status().as_u16();
        if status == 401 || status == 403 {
            return Err(Error::NotConnected);
        }
        let text = reply
            .body_mut()
            .with_config()
            .limit(40 * 1024 * 1024)
            .read_to_string()
            .map_err(|e| Error::Other(e.to_string()))?;
        if status >= 400 || (!redirects && (300..400).contains(&status)) {
            return Err(Error::Other(format!("HTTP {status} from T3 Code")));
        }
        Ok(if id.is_some() { parse_reply(&text) } else { Value::Null })
    }
}

/// A reply is either plain JSON or an event stream whose last data line holds it.
fn parse_reply(text: &str) -> Value {
    serde_json::from_str(text).unwrap_or_else(|_| {
        text.lines()
            .filter_map(|line| line.strip_prefix("data:"))
            .filter_map(|data| serde_json::from_str::<Value>(data.trim()).ok())
            .rfind(|v| v.get("result").is_some() || v.get("error").is_some())
            .unwrap_or(Value::Null)
    })
}

fn read_result(tool: &str, reply: &Value) -> Result<Value, Error> {
    if let Some(error) = reply.get("error") {
        return Err(Error::Other(format!("{tool}: {}", error["message"].as_str().unwrap_or("failed"))));
    }
    let result = &reply["result"];
    let text = result["content"][0]["text"].as_str().unwrap_or_default();
    if result["isError"].as_bool() == Some(true) {
        // Some errors are JSON with a sentence for people inside.
        let inner: Value = serde_json::from_str(text).unwrap_or_default();
        let said = inner["message"].as_str().unwrap_or(text);
        return Err(Error::Refused(format!("{tool}: {}", said.chars().take(300).collect::<String>())));
    }
    match result.get("structuredContent") {
        Some(value) if value.is_object() => Ok(value.clone()),
        _ => serde_json::from_str(text).map_err(|_| Error::Other(format!("{tool}: unexpected answer"))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn network_and_server_failures_are_not_definite_refusals() {
        for text in ["T3 Code did not answer", "HTTP 400 from T3 Code", "HTTP 408 from T3 Code", "HTTP 503 from T3 Code", "answer: unexpected reply"] {
            assert!(!Error::Other(text.into()).refused_delivery());
        }
        assert!(Error::Other("HTTP 404 from T3 Code".into()).refused_delivery());
        assert!(Error::Refused("The question is closed".into()).refused_delivery());
    }

    #[test]
    fn reads_plain_and_streamed_replies() {
        let plain = r#"{"jsonrpc":"2.0","id":2,"result":{"structuredContent":{"a":1},"content":[]}}"#;
        assert_eq!(read_result("t", &parse_reply(plain)).unwrap()["a"], 1);
        let streamed = "event: message\ndata: {\"method\":\"progress\"}\n\nevent: message\ndata: {\"id\":2,\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"{\\\"a\\\":2}\"}]}}\n\n";
        assert_eq!(read_result("t", &parse_reply(streamed)).unwrap()["a"], 2);
    }

    #[test]
    fn tool_errors_are_errors() {
        let reply = json!({ "result": { "isError": true, "content": [{ "text": "no such thread" }] } });
        assert_eq!(read_result("t", &reply), Err(Error::Refused("t: no such thread".into())));
        let reply = json!({ "result": { "isError": true, "content": [{ "text": "{\"code\":\"x\",\"message\":\"Give it a title.\"}" }] } });
        assert_eq!(read_result("t", &reply), Err(Error::Refused("t: Give it a title.".into())));
        assert!(read_result("t", &Value::Null).is_err());
    }
}
