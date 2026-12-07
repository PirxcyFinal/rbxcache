//! The hosts file entries that send Roblox's asset hosts to this PC, and only those entries.
//!
//! Each line is marked `rbxcache-proxy`, so stopping (or the next start, after a crash) takes
//! out what this app wrote and leaves every other line. A host that already has a line from
//! somewhere else is refused: two lines for one name, and the game would not reliably hit the
//! proxy.

use super::rules::MARK;

pub const BASE: &[&str] = &["assetdelivery.roblox.com", "gamejoin.roblox.com", "fts.rbxcdn.com", "contentdelivery.roblox.com"];

/// `text` with this app's lines removed.
pub fn without_ours(text: &str) -> String {
    let newline = if text.contains("\r\n") { "\r\n" } else { "\n" };
    let mut lines: Vec<&str> = text.lines().filter(|line| !line.contains(MARK)).collect();
    while lines.last().is_some_and(|line| line.trim().is_empty()) {
        lines.pop();
    }
    if lines.is_empty() {
        return String::new();
    }
    let mut out = lines.join(newline);
    out.push_str(newline);
    out
}

/// A host in `hosts` that some other line already maps, if there is one.
pub fn foreign(text: &str, hosts: &[String]) -> Option<String> {
    for line in text.lines() {
        if line.contains(MARK) {
            continue;
        }
        let active = line.split('#').next().unwrap_or("").trim();
        let mut parts = active.split_whitespace();
        let Some(_ip) = parts.next() else { continue };
        for name in parts {
            if hosts.iter().any(|host| host.eq_ignore_ascii_case(name)) {
                return Some(name.to_string());
            }
        }
    }
    None
}

/// `text` with a loopback line for each host, after this app's old lines are removed.
pub fn with_ours(text: &str, hosts: &[String], ipv6: bool) -> String {
    let mut out = without_ours(text);
    if !out.is_empty() && !out.ends_with('\n') {
        out.push('\n');
    }
    let newline = if out.contains("\r\n") || text.contains("\r\n") { "\r\n" } else { "\n" };
    if out.ends_with('\n') && newline == "\r\n" && !out.ends_with("\r\n") {
        out.pop();
        out.push_str("\r\n");
    }
    for host in hosts {
        out.push_str(&format!("127.0.0.1 {host} # {MARK}{newline}"));
        if ipv6 {
            out.push_str(&format!("::1 {host} # {MARK}{newline}"));
        }
    }
    out
}

/// The hosts the proxy will answer for: the asset hosts, plus host names from the rules.
pub fn targets(extra: &[String]) -> Vec<String> {
    let mut hosts: Vec<String> = BASE.iter().map(|h| (*h).to_string()).collect();
    for host in extra {
        if !hosts.iter().any(|have| have.eq_ignore_ascii_case(host)) {
            hosts.push(host.clone());
        }
    }
    hosts
}

#[cfg(windows)]
fn file() -> &'static str {
    r"C:\Windows\System32\drivers\etc\hosts"
}

#[cfg(windows)]
pub fn install(hosts: &[String], ipv6: bool) -> Result<(), String> {
    let path = file();
    let text = std::fs::read(path).map_err(|e| format!("Could not read the hosts file ({e}). Start rbxcache as administrator."))?;
    let text = String::from_utf8_lossy(&text);
    if let Some(name) = foreign(&text, hosts) {
        return Err(format!("{name} is already in the hosts file. Take that line out first, then start the proxy."));
    }
    let next = with_ours(&text, hosts, ipv6);
    std::fs::write(path, next.replace('\n', "\r\n").replace("\r\r\n", "\r\n"))
        .map_err(|e| format!("Could not write the hosts file ({e}). Start rbxcache as administrator."))?;
    let _ = std::process::Command::new("ipconfig").args(["/flushdns"]).output();
    Ok(())
}

#[cfg(windows)]
pub fn clear() {
    let path = file();
    let Ok(bytes) = std::fs::read(path) else { return };
    let text = String::from_utf8_lossy(&bytes);
    if !text.contains(MARK) {
        return;
    }
    let next = without_ours(&text);
    if std::fs::write(path, next.replace('\n', "\r\n").replace("\r\r\n", "\r\n")).is_ok() {
        let _ = std::process::Command::new("ipconfig").args(["/flushdns"]).output();
    }
}

#[cfg(not(windows))]
pub fn install(_hosts: &[String], _ipv6: bool) -> Result<(), String> {
    Err("The proxy runs on Windows.".into())
}

#[cfg(not(windows))]
pub fn clear() {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn our_lines_come_out_and_others_stay() {
        let text = "127.0.0.1 example.test # rbxcache-proxy\n127.0.0.1 keep.test\n";
        assert_eq!(without_ours(text), "127.0.0.1 keep.test\n");
        assert_eq!(foreign(text, &["keep.test".into()]).as_deref(), Some("keep.test"));
        assert!(foreign(text, &["example.test".into()]).is_none());
        let next = with_ours("127.0.0.1 keep.test\n", &["assetdelivery.roblox.com".into()], false);
        assert!(next.contains("127.0.0.1 assetdelivery.roblox.com # rbxcache-proxy\n"));
        assert!(next.contains("keep.test"));
        assert_eq!(without_ours(&next), "127.0.0.1 keep.test\n");
    }
}
