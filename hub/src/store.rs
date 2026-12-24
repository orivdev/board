//! Files under `~/.oriv-board`. Everything is readable by this user only.

use serde::{Deserialize, Serialize, de::DeserializeOwned};
use std::{fs, io::Write, path::PathBuf};

pub fn home() -> PathBuf {
    std::env::var_os("ORIV_BOARD_HOME").map_or_else(
        || PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".oriv-board"),
        PathBuf::from,
    )
}

pub fn load<T: DeserializeOwned + Default>(name: &str) -> T {
    match fs::read(home().join(name)) {
        Ok(bytes) => serde_json::from_slice(&bytes).unwrap_or_else(|error| {
            // Never overwrite a file we can't read: keep a copy beside it.
            let _ = fs::copy(home().join(name), home().join(format!("{name}.unreadable")));
            eprintln!("oriv-board: {name} could not be read ({error}); kept a copy and started fresh");
            T::default()
        }),
        Err(_) => T::default(),
    }
}

/// Writes to a temporary file first, so a crash never leaves half a file.
pub fn save<T: Serialize>(name: &str, value: &T) -> Result<(), String> {
    let dir = home();
    fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let temp = dir.join(format!(".{name}.{}", crate::random_hex(4)));
    let mut options = fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
        options.mode(0o600);
        let _ = fs::set_permissions(&dir, fs::Permissions::from_mode(0o700));
    }
    let bytes = serde_json::to_vec_pretty(value).map_err(|e| e.to_string())?;
    let result = options
        .open(&temp)
        .and_then(|mut f| f.write_all(&bytes).and_then(|()| f.sync_all()))
        .and_then(|()| fs::rename(&temp, dir.join(name)));
    if result.is_err() {
        let _ = fs::remove_file(&temp);
    }
    result.map_err(|e| e.to_string())
}

#[derive(Serialize, Deserialize, Clone)]
#[serde(default)]
pub struct Config {
    pub listen: String,
    /// The agent behind the chats, and the one that writes summaries.
    pub chat_agent: Agent,
    pub summary_agent: String,
    /// Off by default, because each summary uses some of the agent's allowance.
    pub auto_summaries: bool,
    /// The most summaries the Board writes by itself in a day.
    pub summary_limit: u32,
    /// Path of the `oriv-layer` program; empty finds it in the usual places.
    pub oriv_layer: String,
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Agent {
    pub instance_id: String,
    pub model: String,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            listen: "127.0.0.1:4777".into(),
            chat_agent: Agent { instance_id: "claudeAgent".into(), model: "claude-sonnet-5-6".into() },
            summary_agent: "claude".into(),
            auto_summaries: false,
            summary_limit: 80,
            oriv_layer: String::new(),
        }
    }
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(default)]
pub struct T3Access {
    pub url: String,
    pub token: String,
    /// When the approval runs out, in milliseconds since 1970; 0 when unknown.
    pub expires_at: u64,
}
