//! Read and change individual Markdown bullets while preserving the surrounding bytes.

use super::{Chief, Picture, digest, learn, limited};
use crate::store;
use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, fs, ops::Range, path::{Path, PathBuf}};

pub(super) const KINDS: [&str; 4] = ["fact", "preference", "decision", "lesson"];

const ROLE: &str = "# Chief of staff

Help me see what needs my attention, what moved and what risks a delay.
Lead with the important decision or action. Say when there is nothing useful to add.
Tell me what I could do next in plain words, based on the evidence.
Learn durable preferences and decisions by proposing notes for me to review.
";

pub(super) fn read_role(home: &Path) -> Result<String, String> {
    fs::read_to_string(seed_role(home)?).map_err(|_| "Could not read the Chief role".into())
}

pub(super) fn seed_role(home: &Path) -> Result<PathBuf, String> {
    use std::io::Write;
    let dir = home.join("roles");
    store::private_dir(&dir).map_err(|_| "Could not create the roles folder")?;
    let path = dir.join("chief.md");
    let mut options = fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    match options.open(&path) {
        Ok(mut file) => file.write_all(ROLE.as_bytes()).map_err(|_| "Could not write the Chief role")?,
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => (),
        Err(_) => return Err("Could not create the Chief role".into()),
    }
    Ok(path)
}

#[derive(Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub(super) struct Entry {
    pub id: String,
    pub scope: String,
    pub kind: String,
    pub text: String,
    pub from: String,
    pub at: String,
    pub until: String,
    pub repeats: u32,
}

impl Entry {
    pub(super) fn revision(&self) -> String {
        super::revision(&[&self.scope, &self.kind, &self.text, &self.from, &self.at, &self.until, &self.repeats.to_string()])
    }
}

#[derive(Clone, Serialize, Deserialize)]
pub(super) struct Diary {
    pub id: String,
    pub day: String,
    pub text: String,
}

pub(super) fn known_scope(scope: &str, picture: &Picture) -> bool {
    matches!(scope, "you" | "lessons") || picture.project(scope).is_some()
}

fn place(home: &Path, scope: &str) -> (PathBuf, String) {
    let dir = home.join("brain");
    match scope {
        "you" | "lessons" => (dir, format!("{scope}.md")),
        diary if diary.strip_prefix("diary/").is_some_and(|date| date.parse::<jiff::civil::Date>().is_ok()) => {
            (dir.join("diary"), format!("{}.md", &diary[6..]))
        }
        _ => {
            let slug = limited(&crate::starter::slug(scope), 75);
            (dir.join("projects"), format!("{slug}-{}.md", &digest(&[scope])[..12]))
        }
    }
}

fn read(dir: &Path, file: &str) -> Result<String, String> {
    match fs::read_to_string(dir.join(file)) {
        Ok(text) => Ok(text),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(String::new()),
        Err(_) => Err("Could not read a brain file".into()),
    }
}

struct Bullet {
    entry: Entry,
    range: Range<usize>,
    indent: String,
    marker: char,
    newline: String,
}

fn bullets(source: &str, scope: &str) -> Vec<Bullet> {
    let mut position = 0;
    let mut duplicate = BTreeMap::new();
    let mut out = Vec::new();
    let mut fence = None;
    for line in source.split_inclusive('\n') {
        let start = position;
        position += line.len();
        let bare = line.trim_end_matches(['\n', '\r']);
        let trimmed = bare.trim_start();
        if trimmed.starts_with("```") || trimmed.starts_with("~~~") {
            let marker = trimmed.as_bytes()[0];
            if fence == Some(marker) { fence = None; }
            else if fence.is_none() { fence = Some(marker); }
            continue;
        }
        if fence.is_some() { continue; }
        let Some((mark, body)) = trimmed.split_at_checked(1) else { continue };
        if !matches!(mark, "-" | "*" | "+") || !body.starts_with([' ', '\t']) { continue; }
        let body = body.trim();
        if body.is_empty() { continue; }
        let mut entry = Entry { scope: scope.into(), kind: "fact".into(), text: body.into(), from: "edited by hand".into(), ..Default::default() };
        if let Some((text, meta)) = body.rsplit_once("<!-- id:")
            && let Some(meta) = meta.strip_suffix("-->")
            && let Some((id, fields)) = meta.trim().split_once(" kind:")
            && id.len() <= 80 && !id.is_empty() && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
        {
            entry.id = id.into();
            entry.text = text.trim_end().into();
            let (kind, rest) = fields.split_once(" from:").unwrap_or((fields, ""));
            if KINDS.contains(&kind) { entry.kind = kind.into(); }
            let (from, dates) = rest.rsplit_once(" at:").unwrap_or((rest, ""));
            entry.from = serde_json::from_str::<String>(from).unwrap_or_else(|_| from.to_owned());
            let (at, remainder) = dates.split_once(" until:").unwrap_or((dates, ""));
            let (until, repeats) = remainder.split_once(" repeats:").unwrap_or((remainder, ""));
            entry.at = at.trim().into();
            entry.until = until.trim().into();
            entry.repeats = repeats.split_whitespace().next().and_then(|n| n.parse().ok()).unwrap_or_default();
        }
        if entry.id.is_empty() {
            let count = duplicate.entry(body).or_insert(0u32);
            let unique = digest(&[scope, body, &count.to_string()]);
            *count += 1;
            entry.id = format!("hand-{}", &unique[..24]);
        }
        out.push(Bullet { entry, range: start..position, indent: bare[..bare.len() - trimmed.len()].into(),
            marker: mark.as_bytes()[0].into(), newline: line[bare.len()..].into() });
    }
    out
}

pub(super) fn diary_scopes(home: &Path) -> Vec<String> {
    let mut scopes: Vec<_> = fs::read_dir(home.join("brain/diary")).into_iter().flatten().filter_map(Result::ok)
        .filter_map(|item| {
            let name = item.file_name();
            let date = name.to_str()?.strip_suffix(".md")?.parse::<jiff::civil::Date>().ok()?;
            Some(format!("diary/{date}"))
        }).collect();
    scopes.sort_unstable_by(|a, b| b.cmp(a));
    scopes
}

pub(super) fn entries(home: &Path, scope: &str) -> Result<Vec<Entry>, String> {
    let (dir, file) = place(home, scope);
    Ok(bullets(&read(&dir, &file)?, scope).into_iter().map(|b| b.entry).collect())
}

fn line(entry: &Entry) -> String {
    // Do not let text or provenance close the comment or introduce more Markdown lines.
    let from = serde_json::to_string(&entry.from).unwrap_or_default().replace("-->", "--\\u003e");
    format!("{} <!-- id:{} kind:{} from:{} at:{} until:{} repeats:{} -->", entry.text,
        entry.id, entry.kind, from, entry.at, entry.until, entry.repeats)
}

fn append(source: &mut String, entry: &Entry) {
    let newline = if source.contains("\r\n") { "\r\n" } else { "\n" };
    if !source.is_empty() && !source.ends_with('\n') { source.push_str(newline); }
    source.push_str(&format!("- {}{newline}", line(entry)));
}

fn write(dir: &Path, file: &str, before: &str, after: &str) -> Result<(), String> {
    if read(dir, file)? != before { return Err("This brain file changed. Open it again before editing.".into()); }
    store::write(dir, file, after.as_bytes()).map_err(|_| "Could not save the brain file".into())
}

pub(super) fn edit(home: &Path, action: &str, entry: Entry) -> Result<(), String> {
    let (dir, file) = place(home, &entry.scope);
    let before = read(&dir, &file)?;
    let mut after = before.clone();
    let list = bullets(&before, &entry.scope);
    let mut matches = list.iter().filter(|b| b.entry.id == entry.id);
    let found = matches.next();
    if matches.next().is_some() { return Err("This brain file has repeated entry ids".into()); }
    match (action, found) {
        ("add", None) => append(&mut after, &entry),
        ("add", Some(_)) => return Ok(()),
        ("edit", Some(b)) => {
            let updated = Entry { from: b.entry.from.clone(), at: b.entry.at.clone(), repeats: b.entry.repeats, ..entry };
            after.replace_range(b.range.clone(), &format!("{}{} {}{}", b.indent, b.marker, line(&updated), b.newline));
        }
        ("remove", Some(b)) => after.replace_range(b.range.clone(), ""),
        _ => return Err("No such brain entry".into()),
    }
    write(&dir, &file, &before, &after)
}

pub(super) fn repeat(home: &Path, scope: &str, id: &str, note_id: &str) -> Result<(), String> {
    let (dir, file) = place(home, scope);
    let before = read(&dir, &file)?;
    let mut entries = bullets(&before, scope).into_iter().filter(|b| b.entry.id == id);
    let bullet = entries.next().filter(|b| b.entry.kind == "lesson").ok_or("The saved lesson is no longer there")?;
    if entries.next().is_some() { return Err("This brain file has repeated entry ids".into()); }
    let original = &before[bullet.range.clone()];
    let (prefix, comment) = original.rsplit_once("<!-- id:").ok_or("The saved lesson has no provenance")?;
    let (meta, suffix) = comment.rsplit_once("-->").ok_or("The saved lesson has no closing comment")?;
    let (base, repeats) = meta.rsplit_once(" repeats:").unwrap_or((meta.trim_end(), ""));
    if repeats.split_whitespace().any(|part| part.strip_prefix("repeat-id:") == Some(note_id)) { return Ok(()); }
    let count = bullet.entry.repeats.saturating_add(1);
    let replacement = format!("{prefix}<!-- id:{base} repeats:{count} repeat-id:{note_id} -->{suffix}");
    let mut after = before.clone();
    after.replace_range(bullet.range, &replacement);
    write(&dir, &file, &before, &after)
}

pub(super) fn valid_entry(text: &str, kind: &str, until: &str) -> bool {
    !text.trim().is_empty() && text.chars().count() <= 1_000 && !text.chars().any(char::is_control)
        && !text.contains("<!--") && !text.contains("-->") && !learn::has_secret(text)
        && KINDS.contains(&kind) && (until.is_empty() || until.parse::<jiff::civil::Date>().is_ok())
}

impl Chief {
    pub(super) fn write_diary(&self) -> Result<(), String> {
        if self.state()?.diary.is_empty() { return Ok(()); }
        self.change(|state| self.save_diary(state))
    }

    pub(super) fn flush_diary_if_on(&self) -> Result<(), String> {
        if self.is_on() && !self.state()?.diary.is_empty() { self.change_when_on(|state| self.save_diary(state))?; }
        Ok(())
    }

    fn save_diary(&self, state: &mut super::State) -> Result<(), String> {
        for diary in &state.diary {
            let dir = self.home.join("brain/diary");
            let file = format!("{}.md", diary.day.parse::<jiff::civil::Date>().map_err(|_| "Invalid diary date")?);
            let before = read(&dir, &file)?;
            if bullets(&before, "").iter().any(|b| b.entry.id == diary.id) { continue; }
            let mut after = before.clone();
            append(&mut after, &Entry { id: diary.id.clone(), text: diary.text.clone(),
                from: "your decision in the Board".into(), at: diary.day.clone(), kind: "decision".into(), ..Entry::default() });
            write(&dir, &file, &before, &after)?;
        }
        state.diary.clear();
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::chief::tests::Temp;

    #[test]
    fn edit_and_remove_keep_handwritten_bytes_and_order() {
        let home = Temp::new();
        let dir = home.path().join("brain");
        let original = "# Words for me\r\n\r\n  * First hand-written bullet\r\nParagraph to keep.\r\n- The target\r\n+ The last bullet\r\n\r\nFinal line";
        store::write(&dir, "you.md", original.as_bytes()).unwrap();
        let existing = entries(home.path(), "you").unwrap();
        assert_eq!(existing.len(), 3);
        let mut add = Entry { id: "new".into(), scope: "you".into(), kind: "lesson".into(), text: "A new note".into(),
            from: "you said \"yes\"".into(), at: "2026-03-02".into(), ..Default::default() };
        edit(home.path(), "add", add.clone()).unwrap();
        assert!(fs::read_to_string(dir.join("you.md")).unwrap().starts_with(original));
        assert_eq!(entries(home.path(), "you").unwrap()[3].from, "you said \"yes\"");
        add.id = existing[1].id.clone();
        add.text = "The updated line".into();
        edit(home.path(), "edit", add.clone()).unwrap();
        let content = fs::read_to_string(dir.join("you.md")).unwrap();
        assert!(content.starts_with("# Words for me\r\n\r\n  * First hand-written bullet\r\nParagraph to keep.\r\n- The updated line "));
        assert!(content.contains("\r\n+ The last bullet\r\n\r\nFinal line\r\n"));
        edit(home.path(), "remove", add).unwrap();
        assert!(fs::read_to_string(dir.join("you.md")).unwrap().starts_with(&original.replace("- The target\r\n", "")));
    }

    #[test]
    fn owner_role_is_written_once() {
        let home = Temp::new();
        assert!(read_role(home.path()).unwrap().contains("Chief of staff"));
        store::write(&home.path().join("roles"), "chief.md", b"my role\n").unwrap();
        assert_eq!(read_role(home.path()).unwrap(), "my role\n");
    }
}
