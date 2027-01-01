//! Update check: compares the running version with the latest GitHub release.
//! Fetching is done by the app (PowerShell on Windows, HttpURLConnection on Android).

use crate::json::Json;

pub const LATEST_RELEASE_API: &str =
    "https://api.github.com/repos/sha-00ain/Cloudora/releases/latest";

fn parts(v: &str) -> Vec<u64> {
    v.trim()
        .trim_start_matches(['v', 'V'])
        .split(['.', '-', '+'])
        .map_while(|p| p.parse::<u64>().ok())
        .collect()
}

/// True when `latest` is a higher version than `current` (1.10 > 1.9, v prefix ignored).
pub fn is_newer(current: &str, latest: &str) -> bool {
    let (a, b) = (parts(current), parts(latest));
    for i in 0..a.len().max(b.len()) {
        let (x, y) = (
            a.get(i).copied().unwrap_or(0),
            b.get(i).copied().unwrap_or(0),
        );
        if x != y {
            return y > x;
        }
    }
    false
}

/// `(tag, page url)` from the GitHub "latest release" reply; drafts and pre-releases are ignored.
pub fn latest_from_json(body: &str) -> Option<(String, String)> {
    let j = Json::parse(body).ok()?;
    if j.get("draft").as_bool() == Some(true) || j.get("prerelease").as_bool() == Some(true) {
        return None;
    }
    let tag = j.get("tag_name").as_str()?.to_string();
    let url = j.get("html_url").str_or("").to_string();
    Some((tag, url))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn versions_compare_numerically() {
        assert!(is_newer("0.2.0", "v0.10.0"));
        assert!(is_newer("1.9", "1.10"));
        assert!(!is_newer("1.0.0", "v1.0"));
        assert!(!is_newer("2.0.0", "1.9.9"));
        assert!(is_newer("0.2.0", "0.2.1-beta"));
    }

    #[test]
    fn release_json() {
        let ok =
            r#"{"tag_name":"v0.3.0","html_url":"https://x/r","draft":false,"prerelease":false}"#;
        assert_eq!(
            latest_from_json(ok),
            Some(("v0.3.0".into(), "https://x/r".into()))
        );
        assert_eq!(
            latest_from_json(r#"{"tag_name":"v1","prerelease":true}"#),
            None
        );
        assert_eq!(latest_from_json("not json"), None);
    }
}
