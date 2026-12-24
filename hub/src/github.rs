//! GitHub, through the `gh` program the user is already signed in to. Read only.

use crate::model::{Fact, Pull, Shipped};
use base64::{Engine, engine::general_purpose::STANDARD};
use serde_json::Value;
use std::process::Command;

fn gh(arguments: &[&str]) -> Option<Value> {
    let program = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"].into_iter().find(|p| std::path::Path::new(p).is_file()).unwrap_or("gh");
    let out = Command::new(program).args(arguments).env("GH_PROMPT_DISABLED", "1").output().ok()?;
    out.status.success().then(|| serde_json::from_slice(&out.stdout).ok()).flatten()
}

pub fn open_pulls(repo: &str) -> Option<Vec<Pull>> {
    let list = gh(&["pr", "list", "-R", repo, "--limit", "20", "--json", "number,title,url,isDraft,statusCheckRollup"])?;
    Some(list.as_array()?.iter().map(|p| Pull {
        repo: repo.into(),
        number: p["number"].as_u64().unwrap_or_default(),
        title: p["title"].as_str().unwrap_or_default().into(),
        url: p["url"].as_str().unwrap_or_default().into(),
        checks: checks(&p["statusCheckRollup"]).into(),
        draft: p["isDraft"].as_bool().unwrap_or_default(),
    }).collect())
}

/// Pull requests merged and releases published since `since` (a date), newest first.
pub fn shipped(repo: &str, since: &str) -> Option<Vec<Shipped>> {
    let merged = gh(&["pr", "list", "-R", repo, "--state", "merged", "--search", &format!("merged:>={since}"), "--limit", "40", "--json", "number,title,url,mergedAt"])?;
    let releases = gh(&["release", "list", "-R", repo, "--exclude-drafts", "--limit", "10", "--json", "name,tagName,publishedAt"]).unwrap_or_default();
    let time = |v: &Value| v.as_str().and_then(|s| s.parse::<jiff::Timestamp>().ok()).and_then(|t| u64::try_from(t.as_millisecond()).ok()).unwrap_or_default();
    let from = format!("{since}T00:00:00Z").parse::<jiff::Timestamp>().ok().and_then(|t| u64::try_from(t.as_millisecond()).ok()).unwrap_or_default();
    let word = |v: &Value| v.as_str().unwrap_or_default().to_owned();
    let mut list: Vec<Shipped> = merged.as_array()?.iter().map(|p| Shipped { kind: "pull".into(), title: word(&p["title"]), url: word(&p["url"]), at: time(&p["mergedAt"]) }).collect();
    list.extend(releases.as_array().into_iter().flatten().filter_map(|r| {
        let (tag, name, at) = (word(&r["tagName"]), word(&r["name"]), time(&r["publishedAt"]));
        (at >= from).then(|| Shipped { kind: "release".into(), title: if name.is_empty() { tag.clone() } else { name }, url: format!("https://github.com/{repo}/releases/tag/{tag}"), at })
    }));
    list.sort_by_key(|s| std::cmp::Reverse(s.at));
    Some(list)
}

fn checks(rollup: &Value) -> &'static str {
    let Some(list) = rollup.as_array().filter(|l| !l.is_empty()) else { return "none" };
    let of = |c: &Value| {
        let text = |k: &str| c[k].as_str().unwrap_or_default().to_owned();
        if c.get("state").is_some() { text("state") } else if text("status") == "COMPLETED" { text("conclusion") } else { "PENDING".into() }
    };
    let states: Vec<String> = list.iter().map(of).collect();
    if states.iter().any(|s| matches!(s.as_str(), "FAILURE" | "ERROR" | "TIMED_OUT" | "CANCELLED" | "ACTION_REQUIRED" | "STARTUP_FAILURE")) {
        "failing"
    } else if states.iter().any(|s| matches!(s.as_str(), "PENDING" | "EXPECTED")) {
        "running"
    } else {
        "passing"
    }
}

/// GitHub follows a renamed repository to its new name.
pub fn current_name(repo: &str) -> Option<String> {
    gh(&["api", &format!("repos/{repo}")])?["full_name"].as_str().map(str::to_owned)
}

pub fn files(repo: &str) -> Option<Vec<(String, u64)>> {
    let tree = gh(&["api", &format!("repos/{repo}/git/trees/HEAD?recursive=1")])?;
    Some(tree["tree"].as_array()?.iter().filter(|f| f["type"] == "blob").filter_map(|f| {
        Some((f["path"].as_str()?.to_owned(), f["size"].as_u64().unwrap_or_default()))
    }).collect())
}

pub fn file(repo: &str, path: &str) -> Option<String> {
    let path: String = path.bytes().map(|b| if b.is_ascii_alphanumeric() || b"-_./~".contains(&b) { (b as char).to_string() } else { format!("%{b:02X}") }).collect();
    let reply = gh(&["api", &format!("repos/{repo}/contents/{path}")])?;
    let packed: String = reply["content"].as_str()?.split_whitespace().collect();
    String::from_utf8(STANDARD.decode(packed).ok()?).ok()
}

/// Works out the tools behind a project from its file names and package lists. No agent needed.
pub fn stack(files: &[(String, u64)], read: impl Fn(&str) -> Option<String>) -> Vec<Fact> {
    let mut facts: Vec<Fact> = Vec::new();
    let mut add = |name: &str, value: &str| match facts.iter_mut().find(|f| f.name == name) {
        Some(fact) if fact.value.split(", ").any(|v| v == value) => {}
        Some(fact) => { fact.value.push_str(", "); fact.value.push_str(value); }
        None => facts.push(Fact { name: name.into(), value: value.into() }),
    };
    let ours = |p: &str| !["node_modules/", "vendor/", "third_party/", "Pods/", "testdata/", "fixtures/"].iter().any(|x| p.contains(x));
    let shallow = |name: &str| {
        let mut found: Vec<&str> = files.iter().map(|f| f.0.as_str()).filter(|p| ours(p) && p.rsplit('/').next() == Some(name) && p.matches('/').count() <= 3).collect();
        found.sort_by_key(|p| p.matches('/').count());
        found.truncate(3);
        found
    };
    let count = |ending: &str| files.iter().filter(|f| ours(&f.0) && f.0.ends_with(ending)).count();
    let mut languages = [("Swift", ".swift"), ("Rust", ".rs"), ("Go", ".go"), ("TypeScript", ".ts"), ("TypeScript", ".tsx"), ("JavaScript", ".js"), ("Python", ".py"), ("Kotlin", ".kt"), ("Dart", ".dart")]
        .map(|(name, ending)| (count(ending), name));
    languages.sort_by_key(|l| std::cmp::Reverse(l.0));
    let most = languages[0].0;
    for (n, name) in languages {
        if n >= 3 && n * 12 >= most { add("Languages", name); }
    }
    let known = [
        ("App", "react-native", "React Native"), ("App", "expo", "Expo"), ("Web", "next", "Next.js"), ("Web", "react", "React"), ("Web", "vue", "Vue"),
        ("Web", "@angular/core", "Angular"), ("Web", "svelte", "Svelte"), ("Web", "astro", "Astro"), ("Web", "vite", "Vite"), ("Web", "tailwindcss", "Tailwind CSS"),
        ("Maps", "maplibre-gl", "MapLibre"), ("Maps", "leaflet", "Leaflet"), ("Maps", "ol", "OpenLayers"), ("Maps", "cesium", "Cesium"), ("Server", "express", "Express"), ("Server", "hono", "Hono"),
        ("Tests", "@playwright/test", "Playwright"), ("Tests", "vitest", "Vitest"), ("Tests", "jest", "Jest"),
    ];
    for path in shallow("package.json") {
        let Some(package) = read(path).and_then(|t| serde_json::from_str::<Value>(&t).ok()) else { continue };
        for (group, key, name) in known {
            if ["dependencies", "devDependencies"].iter().any(|d| package[d].get(key).is_some()) { add(group, name); }
        }
    }
    let has = |text: &str, list: &[(&str, &str, &str)], add: &mut dyn FnMut(&str, &str)| {
        for (group, key, name) in list { if text.contains(key) { add(group, name); } }
    };
    for path in shallow("go.mod") {
        if let Some(text) = read(path) {
            has(&text, &[("Server", "gin-gonic/gin", "Gin"), ("Server", "go-chi/chi", "chi"), ("Server", "gofiber/fiber", "Fiber"), ("Data", "jackc/pgx", "PostgreSQL"), ("Data", "lib/pq", "PostgreSQL"), ("Data", "sqlite", "SQLite"), ("Data", "go-redis", "Redis"), ("Data", "clickhouse", "ClickHouse")], &mut add);
        }
    }
    for path in shallow("Cargo.toml") {
        if let Some(text) = read(path) {
            has(&text, &[("Server", "axum", "axum"), ("Server", "actix-web", "Actix"), ("Data", "sqlx", "SQLx"), ("Data", "rusqlite", "SQLite"), ("App", "tauri", "Tauri")], &mut add);
        }
    }
    for name in ["requirements.txt", "pyproject.toml"] {
        for path in shallow(name) {
            if let Some(text) = read(path) {
                has(&text, &[("Server", "fastapi", "FastAPI"), ("Server", "django", "Django"), ("Server", "flask", "Flask"), ("Data", "psycopg", "PostgreSQL"), ("Data", "duckdb", "DuckDB"), ("Maps", "rasterio", "Rasterio"), ("Maps", "geopandas", "GeoPandas")], &mut add);
            }
        }
    }
    for name in ["docker-compose.yml", "compose.yml", "compose.yaml", "docker-compose.yaml"] {
        for path in shallow(name) {
            add("Runs in", "Docker");
            if let Some(text) = read(path) {
                has(&text, &[("Data", "postgis", "PostGIS"), ("Data", "image: postgres", "PostgreSQL"), ("Data", "image: redis", "Redis"), ("Data", "clickhouse", "ClickHouse"), ("Data", "minio", "MinIO"), ("Maps", "martin", "Martin"), ("Maps", "geoserver", "GeoServer")], &mut add);
            }
        }
    }
    if !shallow("project.yml").is_empty() || files.iter().any(|f| f.0.contains(".xcodeproj/")) { add("App", "SwiftUI, Xcode"); }
    if files.iter().any(|f| f.0.starts_with(".github/workflows/")) { add("Checks", "GitHub Actions"); }
    facts
}

/// The files most likely to hold colours, type and spacing, smallest set that fits an agent.
pub fn design_files(files: &[(String, u64)]) -> Vec<String> {
    let score = |p: &str| -> u32 {
        let low = p.to_lowercase();
        if ["node_modules/", "vendor/", "test", ".min.", "dist/", "build/", ".snap", ".lock"].iter().any(|x| low.contains(x)) { return 0; }
        if !["css", "scss", "swift", "ts", "tsx", "js", "json", "md", "kt", "dart"].contains(&low.rsplit('.').next().unwrap_or_default()) { return 0; }
        [("token", 5), ("design-system", 5), ("designsystem", 5), ("theme", 4), ("palette", 4), ("colors", 4), ("colours", 4), ("design", 3), ("typography", 3), ("tailwind.config", 3), ("globals.css", 3), ("styles.css", 2), ("style.css", 2), ("index.css", 2)]
            .iter().filter(|(word, _)| low.contains(word)).map(|(_, points)| points).sum()
    };
    let mut picked: Vec<(u32, &str)> = files.iter().filter(|f| (80..40_000).contains(&f.1)).map(|f| (score(&f.0), f.0.as_str())).filter(|f| f.0 > 0).collect();
    picked.sort_by_key(|(points, path)| (std::cmp::Reverse(*points), path.matches('/').count(), *path));
    picked.into_iter().take(8).map(|f| f.1.to_owned()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn check_states() {
        assert_eq!(checks(&json!([])), "none");
        assert_eq!(checks(&json!([{ "status": "COMPLETED", "conclusion": "SUCCESS" }, { "status": "IN_PROGRESS" }])), "running");
        assert_eq!(checks(&json!([{ "state": "FAILURE" }, { "status": "QUEUED" }])), "failing");
        assert_eq!(checks(&json!([{ "status": "COMPLETED", "conclusion": "SKIPPED" }])), "passing");
    }

    #[test]
    fn reads_a_stack() {
        let mut files: Vec<(String, u64)> = (0..9).map(|n| (format!("web/src/{n}.tsx"), 9)).collect();
        files.extend((0..5).map(|n| (format!("api/{n}.go"), 9)));
        files.extend(["web/package.json", "node_modules/x/package.json", "go.mod"].map(|p| (p.to_owned(), 9)));
        let facts = stack(&files, |p| match p {
            "web/package.json" => Some(r#"{"dependencies":{"react":"19","maplibre-gl":"5"}}"#.into()),
            "go.mod" => Some("require github.com/jackc/pgx/v5".into()),
            other => panic!("should not read {other}"),
        });
        let get = |n: &str| facts.iter().find(|f| f.name == n).map(|f| f.value.as_str());
        assert_eq!((get("Languages"), get("Web"), get("Maps"), get("Data")), (Some("TypeScript, Go"), Some("React"), Some("MapLibre"), Some("PostgreSQL")));
    }

    #[test]
    fn picks_design_files() {
        let files = [("src/a.ts", 100), ("src/theme/tokens.css", 900), ("node_modules/x/tokens.css", 900), ("docs/design.md", 500)].map(|(p, s)| (p.to_owned(), s));
        assert_eq!(design_files(&files), ["src/theme/tokens.css", "docs/design.md"]);
    }
}
