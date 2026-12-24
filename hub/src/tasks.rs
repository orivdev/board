//! Each project's list of tasks. An agent keeps it up to date from what the sessions say;
//! the owner's own changes always win.

use crate::{model::Task, random_hex};

const DAY: u64 = 24 * 3600 * 1000;
pub const STATES: [&str; 4] = ["doing", "next", "waiting", "done"];

/// Puts a freshly read list into the one already kept.
pub fn merge(kept: &[Task], read: Vec<Task>, now: u64) -> Vec<Task> {
    let mut list: Vec<Task> = kept.to_vec();
    let mut seen: Vec<String> = Vec::new();
    for new in read {
        let title = new.title.trim().trim_end_matches('.').to_owned();
        if title.is_empty() || !STATES.contains(&new.state.as_str()) { continue; }
        let known = list.iter_mut().find(|t| (!new.id.is_empty() && t.id == new.id) || t.title.eq_ignore_ascii_case(&title));
        if let Some(task) = known {
            seen.push(task.id.clone());
            // Removed or ticked by the owner: leave it.
            if task.state == "removed" || (task.set && task.state == "done") { continue; }
            if !task.mine { task.title = title; }
            if task.state != new.state { task.at = now; task.state = new.state; task.set = false; }
            task.note = new.note;
            if new.thread.is_some() { task.thread = new.thread; }
            task.you = new.you && task.state == "waiting";
            task.missed = 0;
        } else {
            let id = random_hex(4);
            seen.push(id.clone());
            list.push(Task { id, title, note: new.note, you: new.you && new.state == "waiting", state: new.state, at: now, thread: new.thread, ..Default::default() });
        }
    }
    for task in &mut list {
        if !seen.contains(&task.id) { task.missed += 1; }
    }
    list.retain(|t| match t.state.as_str() {
        "done" => t.at + 7 * DAY > now,
        "removed" => t.at + 14 * DAY > now,
        // One odd answer should not make a task vanish; two in a row means it's no longer relevant.
        _ => t.mine || t.missed < 2,
    });
    list
}

/// The owner's own change to a task.
pub fn change(list: &mut Vec<Task>, action: &str, id: &str, value: &str, now: u64) -> Result<(), String> {
    let value = value.trim();
    if action == "add" {
        if value.is_empty() { return Err("The task is empty".into()); }
        // The app chooses the id, so sending twice adds one task.
        if id.is_empty() || !list.iter().any(|t| t.id == id) {
            let id = if id.is_empty() { random_hex(4) } else { id.chars().take(40).collect() };
            list.push(Task { id, title: value.chars().take(300).collect(), state: "next".into(), at: now, mine: true, ..Default::default() });
        }
        return Ok(());
    }
    let task = list.iter_mut().find(|t| t.id == id && t.state != "removed").ok_or("That task is no longer on the list")?;
    match action {
        "state" if STATES.contains(&value) => task.state = value.into(),
        "remove" => task.state = "removed".into(),
        _ => return Err("Unknown change".into()),
    }
    task.at = now;
    task.set = true;
    task.you = false;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn task(id: &str, title: &str, state: &str) -> Task {
        Task { id: id.into(), title: title.into(), state: state.into(), at: 1000, ..Default::default() }
    }

    #[test]
    fn keeps_ids_and_follows_the_work() {
        let kept = [task("a", "Build it", "doing"), task("b", "Ship it", "next")];
        let list = merge(&kept, vec![task("a", "Build the page", "done"), task("", "ship it.", "doing"), task("", "Tell people", "next"), task("", "Bad", "someday")], 5000);
        let seen: Vec<_> = list.iter().map(|t| (t.title.as_str(), t.state.as_str(), t.at)).collect();
        assert_eq!(seen, [("Build the page", "done", 5000), ("ship it", "doing", 5000), ("Tell people", "next", 5000)]);
        assert_eq!(list[1].id, "b");
    }

    #[test]
    fn the_owner_wins() {
        let mut list = vec![task("a", "One", "doing"), task("b", "Two", "next")];
        change(&mut list, "state", "a", "done", 2000).unwrap();
        change(&mut list, "remove", "b", "", 2000).unwrap();
        change(&mut list, "add", "c", " Mine ", 2000).unwrap();
        change(&mut list, "add", "c", "Mine", 2000).unwrap();
        assert!(change(&mut list, "state", "a", "nonsense", 2000).is_err());
        let mut list = merge(&list, vec![task("a", "One", "doing"), task("", "two", "doing"), task("c", "Reworded", "doing")], 3000);
        let seen: Vec<_> = list.iter().map(|t| (t.title.as_str(), t.state.as_str())).collect();
        assert_eq!(seen, [("One", "done"), ("Two", "removed"), ("Mine", "doing")]);
        // A removed task can't be brought back by an older screen.
        let two = list.iter().find(|t| t.title == "Two").unwrap().id.clone();
        assert!(change(&mut list, "state", &two, "doing", 9).is_err());
    }

    #[test]
    fn old_and_forgotten_tasks_leave() {
        let mut list = vec![task("a", "Old", "done"), task("b", "Gone", "next"), Task { mine: true, ..task("c", "Mine", "next") }];
        list = merge(&list, vec![], 1000 + DAY);
        assert_eq!(list.len(), 3);
        list = merge(&list, vec![], 1000 + 8 * DAY);
        assert_eq!(list.iter().map(|t| t.id.as_str()).collect::<Vec<_>>(), ["c"]);
    }
}
