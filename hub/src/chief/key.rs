//! Claude credentials stay outside the Board's settings and state.

use crate::store;
use std::{fs, io::{self, Read}, path::Path};

pub(super) const NAME: &str = "claude.key";

pub(super) fn valid(key: &str) -> bool {
    (28..=256).contains(&key.len()) && key.starts_with("sk-ant-")
        && key.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
}

pub fn set(home: &Path, key: &str) -> Result<(), String> {
    let key = key.trim();
    if !valid(key) { return Err("Enter an Anthropic API key".into()); }
    store::write(home, NAME, key.as_bytes()).map_err(|_| "Could not save the Claude key".into())
}

pub fn remove(home: &Path) -> Result<(), String> {
    match fs::remove_file(home.join(NAME)) {
        Ok(()) => fs::File::open(home).and_then(|f| f.sync_all()).map_err(|_| "Could not remove the Claude key".into()),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(_) => Err("Could not remove the Claude key".into()),
    }
}

pub fn read(home: &Path) -> Result<Option<String>, String> {
    let path = home.join(NAME);
    let bad = || "Could not read the Claude key. Check that it is a regular file with mode 0600.".to_owned();
    let metadata = match fs::symlink_metadata(&path) {
        Ok(m) => m,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(_) => return Err(bad()),
    };
    if !metadata.is_file() { return Err(bad()); }
    let file = fs::File::open(path).map_err(|_| bad())?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::{MetadataExt, PermissionsExt};
        let opened = file.metadata().map_err(|_| bad())?;
        if opened.permissions().mode() & 0o7777 != 0o600 || opened.ino() != metadata.ino() || opened.dev() != metadata.dev() {
            return Err(bad());
        }
    }
    let mut key = String::new();
    file.take(257).read_to_string(&mut key).map_err(|_| bad())?;
    if !valid(&key) { return Err(bad()); }
    Ok(Some(key))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::chief::{Settings, tests::Temp};

    #[test]
    fn keeps_only_a_private_key_file_and_removes_it_idempotently() {
        let dir = Temp::new();
        let chief = dir.chief(Settings::default());
        let sample = "sk-ant-api03-G4CbqLYx4ie30crTnA1NS5vS";
        assert!(set(dir.path(), "human-readable but invalid").unwrap_err().starts_with("Enter"));
        set(dir.path(), sample).unwrap();
        assert_eq!(read(dir.path()).unwrap().as_deref(), Some(sample));
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(fs::metadata(dir.path().join(NAME)).unwrap().permissions().mode() & 0o777, 0o600);
        }
        let snap = chief.view();
        assert_eq!(snap["whoPays"], "key");
        assert!(!snap.to_string().contains(sample));
        assert!(!fs::read_to_string(dir.path().join("config.json")).unwrap().contains(sample));
        remove(dir.path()).unwrap();
        remove(dir.path()).unwrap();
        assert!(read(dir.path()).unwrap().is_none());
        assert_eq!(chief.view()["whoPays"], "plan");
    }
}
