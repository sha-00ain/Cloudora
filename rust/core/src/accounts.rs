//! Several Telegram accounts without extra RAM: each account has its own data folder and the app
//! runs one account at a time. Switching starts a fresh process with `--account=N` and exits the
//! old one, so a second TDLib instance only exists while the user actually uses that account.

use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Account {
    pub id: u32,
    pub label: String,
}

fn list_path(base: &Path) -> PathBuf {
    base.join("accounts.txt")
}

/// Account 0 (the original data folder) always exists.
pub fn load(base: &Path) -> Vec<Account> {
    let mut out = vec![Account {
        id: 0,
        label: "Main".into(),
    }];
    if let Ok(text) = std::fs::read_to_string(list_path(base)) {
        for line in text.lines() {
            let Some((id, label)) = line.split_once('|') else {
                continue;
            };
            let Ok(id) = id.trim().parse::<u32>() else {
                continue;
            };
            let label = label.trim().replace(['\n', '|'], " ");
            if id == 0 {
                if !label.is_empty() {
                    out[0].label = label;
                }
            } else if !out.iter().any(|a| a.id == id) {
                out.push(Account { id, label });
            }
        }
    }
    out
}

pub fn save(base: &Path, list: &[Account]) {
    let _ = std::fs::create_dir_all(base);
    let text: String = list
        .iter()
        .map(|a| format!("{}|{}\n", a.id, a.label.replace(['\n', '|'], " ")))
        .collect();
    let _ = std::fs::write(list_path(base), text);
}

/// Adds a new account entry and returns its id.
pub fn add(base: &Path) -> u32 {
    let mut list = load(base);
    let id = list.iter().map(|a| a.id).max().unwrap_or(0) + 1;
    list.push(Account {
        id,
        label: format!("Account {id}"),
    });
    save(base, &list);
    id
}

pub fn set_label(base: &Path, id: u32, label: &str) {
    let label = label.trim();
    if label.is_empty() {
        return;
    }
    let mut list = load(base);
    if let Some(a) = list.iter_mut().find(|a| a.id == id) {
        if a.label != label {
            a.label = label.to_string();
            save(base, &list);
        }
    }
}

/// Removes the entry and its local data folder (the Telegram session is left untouched on the server).
pub fn remove(base: &Path, id: u32) {
    if id == 0 {
        return;
    }
    let mut list = load(base);
    list.retain(|a| a.id != id);
    save(base, &list);
    let _ = std::fs::remove_dir_all(dir_for(base, id));
}

/// Data folder of an account: the base folder for account 0.
pub fn dir_for(base: &Path, id: u32) -> PathBuf {
    if id == 0 {
        base.to_path_buf()
    } else {
        base.join("accounts").join(id.to_string())
    }
}

/// `--account=N` from the command line (0 when absent).
pub fn from_args(args: &[String]) -> u32 {
    args.iter()
        .find_map(|a| a.strip_prefix("--account="))
        .and_then(|v| v.parse().ok())
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn add_switch_remove() {
        let d = std::env::temp_dir().join(format!("cloudora-acc-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        assert_eq!(load(&d).len(), 1);
        let a = add(&d);
        let b = add(&d);
        assert_eq!((a, b), (1, 2));
        set_label(&d, 1, "Work | phone");
        let l = load(&d);
        assert_eq!(l.len(), 3);
        assert_eq!(l[1].label, "Work   phone");
        assert_eq!(dir_for(&d, 0), d);
        assert_eq!(dir_for(&d, 2), d.join("accounts").join("2"));
        remove(&d, 1);
        assert_eq!(load(&d).len(), 2);
        remove(&d, 0);
        assert_eq!(load(&d)[0].id, 0);
        let args: Vec<String> = vec!["x".into(), "--account=2".into()];
        assert_eq!(from_args(&args), 2);
        assert_eq!(from_args(&[]), 0);
        let _ = std::fs::remove_dir_all(&d);
    }
}
