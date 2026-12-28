//! Checks public sites independently of model runs. Each probe connects only to a
//! public address from its own DNS lookup, without proxies, cookies or redirects.

use super::{Chief, MINUTE, Site, learn, millis};
use jiff::Zoned;
use serde::{Deserialize, Serialize};
use std::{net::{IpAddr, Ipv4Addr}, time::Duration};
use ureq::{
    Agent, Error, config::Config, http::Uri,
    unversioned::{resolver::{DefaultResolver, ResolvedSocketAddrs, Resolver}, transport::{DefaultConnector, NextTimeout}},
};

const INTERVAL: u64 = 5 * MINUTE;

#[derive(Clone, Serialize, Deserialize)]
pub(super) struct Health {
    pub state: String,
    pub checked_at: u64,
    failed: u8,
}

impl Default for Health {
    fn default() -> Self { Self { state: "unknown".into(), checked_at: 0, failed: 0 } }
}

impl Health {
    fn record(&mut self, healthy: bool, now: u64) -> Option<&'static str> {
        if self.checked_at.saturating_add(INTERVAL) > now { return None; }
        self.checked_at = now;
        if healthy {
            self.failed = 0;
            let was_down = self.state == "down";
            self.state = "up".into();
            was_down.then_some("site-back")
        } else {
            self.failed = self.failed.saturating_add(1);
            if self.failed == 2 {
                self.state = "down".into();
                Some("site-down")
            } else { None }
        }
    }
}

pub(super) fn valid_url(url: &str) -> bool {
    if url.len() > 1_000 || learn::has_secret(url) { return false; }
    let Ok(uri) = url.parse::<Uri>() else { return false };
    if !matches!(uri.scheme_str(), Some("http" | "https")) || uri.authority().is_none_or(|a| a.as_str().contains('@')) {
        return false;
    }
    let Some(host) = uri.host() else { return false };
    host.trim_matches(['[', ']']).parse::<IpAddr>().map_or_else(
        |_| {
            let host = host.trim_end_matches('.').to_ascii_lowercase();
            host.contains('.') && !host.ends_with(".local") && !host.ends_with(".localhost")
                && !host.ends_with(".internal") && !host.ends_with(".home.arpa")
        },
        public,
    )
}

fn public(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => {
            let [a, b, c, _] = ip.octets();
            !(a == 0 || a >= 224 || ip.is_private() || ip.is_loopback() || ip.is_link_local()
                || ip.is_documentation() || ip == Ipv4Addr::BROADCAST || (a == 100 && (64..128).contains(&b))
                || (a == 192 && b == 0 && c == 0) || (a == 198 && [18, 19].contains(&b)))
        }
        IpAddr::V6(ip) => {
            let [a, b, ..] = ip.segments();
            // Use global unicast and exclude common embedded IPv4 and special ranges.
            a & 0xe000 == 0x2000 && a != 0x2002 && !(a == 0x2001 && (b < 0x0200 || b == 0x0db8))
                && !(a == 0x3fff && b < 0x1000)
        }
    }
}

#[derive(Debug)]
struct PublicResolver;

impl Resolver for PublicResolver {
    fn resolve(&self, uri: &Uri, config: &Config, timeout: NextTimeout) -> Result<ResolvedSocketAddrs, Error> {
        let addresses = DefaultResolver::default().resolve(uri, config, timeout)?;
        let mut allowed = self.empty();
        for address in addresses.iter().filter(|a| public(a.ip())) { allowed.push(*address); }
        if allowed.is_empty() { Err(Error::HostNotFound) } else { Ok(allowed) }
    }
}

fn reachable(site: &Site) -> bool {
    let config = Config::builder().timeout_global(Some(Duration::from_secs(4))).proxy(None)
        .max_redirects(0).max_redirects_will_error(false).http_status_as_error(false).build();
    let agent = Agent::with_parts(config, DefaultConnector::default(), PublicResolver);
    let alive = |s: u16| (200..400).contains(&s);
    if agent.head(&site.url).call().is_ok_and(|r| alive(r.status().as_u16())) { return true; }
    agent.get(&site.url).call().is_ok_and(|r| alive(r.status().as_u16()))
}

pub(super) fn probe(chief: &Chief, now: &Zoned) -> Result<(), String> {
    let settings = chief.settings()?;
    if !settings.on || settings.sites.is_empty() { return Ok(()); }
    let at = millis(now);
    let state = chief.state()?;
    let due: Vec<_> = settings.sites.iter().filter(|s| state.sites.get(&s.id())
        .is_none_or(|h| at.saturating_sub(h.checked_at) >= INTERVAL)).collect();
    if due.is_empty() { return Ok(()); }
    let results = std::thread::scope(|scope| {
        let checks: Vec<_> = due.into_iter().map(|site| (site, scope.spawn(move || reachable(site)))).collect();
        checks.into_iter().filter_map(|(site, worker)| Some((site, worker.join().ok()?))).collect::<Vec<_>>()
    });
    // Discard probes for sites removed while the requests were in flight.
    let current = chief.settings()?;
    if !current.on { return Ok(()); }
    chief.change(|state| {
        state.sites.retain(|id, _| current.sites.iter().any(|s| s.id() == *id));
        for (site, ok) in results {
            let id = site.id();
            if !current.sites.iter().any(|s| s.id() == id) { continue; }
            let health = state.sites.entry(id.clone()).or_default();
            if let Some(kind) = health.record(ok, at) {
                let message = format!("{} is {}", site.url, if ok { "back up" } else { "down" });
                state.event(format!("{kind}:{id}:{at}"), at, kind, &site.project, &message);
            }
        }
        Ok(())
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_credentials_and_local_targets() {
        for url in ["file:///tmp/a", "http://localhost", "http://127.0.0.1", "http://169.254.169.254", "http://[::ffff:10.0.0.1]", "http://host.local", "https://secret@host.example", "https://host.example/?token=a"] {
            assert!(!valid_url(url), "{url}");
        }
        assert!(valid_url("https://example.org/about"));
    }

    #[test]
    fn needs_two_separated_failures_and_reports_recovery_once() {
        let mut h = Health::default();
        assert_eq!(h.record(false, INTERVAL), None);
        assert_eq!(h.record(false, INTERVAL + 1), None);
        assert_eq!(h.record(false, 2 * INTERVAL), Some("site-down"));
        assert_eq!(h.record(false, 3 * INTERVAL), None);
        assert_eq!(h.record(true, 4 * INTERVAL), Some("site-back"));
        assert_eq!(h.record(true, 5 * INTERVAL), None);
    }
}
