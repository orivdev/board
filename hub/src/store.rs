//! Files under `~/.oriv-board`. Everything is readable by this user only.

use serde::{Deserialize, Serialize, de::DeserializeOwned};
use std::{fs, io::Write, path::{Path, PathBuf}};

pub fn home() -> PathBuf {
    // Tests never touch the owner's own Board files.
    #[cfg(test)]
    return std::env::temp_dir().join(format!("oriv-board-test-{}", std::process::id()));
    #[cfg(not(test))]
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

/// A missing file starts fresh. An unreadable ledger must stop a new charge or send.
pub fn read_in<T: DeserializeOwned + Default>(dir: &Path, name: &str) -> Result<T, String> {
    match fs::read(dir.join(name)) {
        Ok(bytes) => serde_json::from_slice(&bytes).map_err(|_| format!("Could not read {name}")),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(T::default()),
        Err(_) => Err(format!("Could not read {name}")),
    }
}

pub fn save<T: Serialize>(name: &str, value: &T) -> Result<(), String> {
    save_in(&home(), name, value)
}

pub fn save_in<T: Serialize>(dir: &Path, name: &str, value: &T) -> Result<(), String> {
    write(dir, name, &serde_json::to_vec_pretty(value).map_err(|e| e.to_string())?)
}

pub fn private_dir(dir: &Path) -> std::io::Result<()> {
    let mut builder = fs::DirBuilder::new();
    builder.recursive(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt;
        builder.mode(0o700);
    }
    builder.create(dir)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(dir, fs::Permissions::from_mode(0o700))?;
    }
    Ok(())
}

/// Replace the file atomically and make the rename durable before sending anything.
pub fn write(dir: &Path, name: &str, bytes: &[u8]) -> Result<(), String> {
    private_dir(dir).map_err(|e| e.to_string())?;
    let temp = dir.join(format!(".{name}.{}", crate::random_hex(8)));
    let mut options = fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let result = options.open(&temp)
        .and_then(|mut f| {
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                f.set_permissions(fs::Permissions::from_mode(0o600))?;
            }
            f.write_all(bytes)?;
            f.sync_all()
        })
        .and_then(|()| fs::rename(&temp, dir.join(name)))
        .and_then(|()| fs::File::open(dir)?.sync_all());
    if result.is_err() { let _ = fs::remove_file(&temp); }
    result.map_err(|_| format!("Could not write {name}"))
}

pub fn lock_file(dir: &Path, name: &str) -> Result<fs::File, String> {
    private_dir(dir).map_err(|_| "Could not create the Board folder")?;
    let mut options = fs::OpenOptions::new();
    options.write(true).read(true).create(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    options.open(dir.join(name)).map_err(|_| format!("Could not open {name}"))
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
    pub chief: crate::chief::Settings,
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
            chief: Default::default(),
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
