//! Replace rules for traffic the proxy has already decrypted, and the presets they are saved as.
//!
//! A rule names a host and a path (empty means any), a direction, and what to change: the body
//! as text, a regex, one JSON field, a header, or a query parameter. Rules run in order. A rule
//! that cannot be applied (a bad regex, JSON that is not JSON) is skipped, so one mistake does
//! not drop the request.

use serde::{Deserialize, Serialize};

pub const MARK: &str = "rbxcache-proxy";

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Direction {
    Both,
    Request,
    Response,
}

impl Direction {
    pub fn label(self) -> &'static str {
        match self {
            Self::Both => "Both",
            Self::Request => "Request",
            Self::Response => "Response",
        }
    }

    pub fn matches(self, direction: &str) -> bool {
        self == Self::Both || (self == Self::Request && direction == "request") || (self == Self::Response && direction == "response")
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Plain,
    Regex,
    Json,
    Header,
    Query,
}

impl Kind {
    pub fn label(self) -> &'static str {
        match self {
            Self::Plain => "Text",
            Self::Regex => "Regex",
            Self::Json => "JSON path",
            Self::Header => "Header",
            Self::Query => "Query",
        }
    }

    pub const ALL: [Self; 5] = [Self::Plain, Self::Regex, Self::Json, Self::Header, Self::Query];
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Rule {
    pub enabled: bool,
    pub direction: Direction,
    pub host: String,
    pub path: String,
    pub kind: Kind,
    pub find: String,
    pub replace: String,
}

impl Default for Rule {
    fn default() -> Self {
        Self {
            enabled: true,
            direction: Direction::Both,
            host: String::new(),
            path: String::new(),
            kind: Kind::Plain,
            find: String::new(),
            replace: String::new(),
        }
    }
}

impl Rule {
    fn applies(&self, direction: &str, host: &str, path: &str) -> bool {
        self.enabled && self.direction.matches(direction) && filter(&self.host, host) && filter(&self.path, path) && !self.find.is_empty()
    }
}

fn filter(pattern: &str, value: &str) -> bool {
    let pattern = pattern.trim();
    if pattern.is_empty() {
        return true;
    }
    let (negate, needle) = pattern.strip_prefix("!=").map(|n| (true, n.trim())).unwrap_or((false, pattern));
    if needle.is_empty() {
        return true;
    }
    let contains = value.to_ascii_lowercase().contains(&needle.to_ascii_lowercase());
    if negate {
        !contains
    } else {
        contains
    }
}

/// Body rules, on bytes that are already decompressed when they were compressed.
pub fn apply_body(rules: &[Rule], direction: &str, host: &str, path: &str, body: &[u8]) -> Vec<u8> {
    let mut current = body.to_vec();
    for rule in rules {
        if !matches!(rule.kind, Kind::Plain | Kind::Regex | Kind::Json) || !rule.applies(direction, host, path) {
            continue;
        }
        if let Some(next) = apply_one(rule, &current) {
            current = next;
        }
    }
    current
}

fn apply_one(rule: &Rule, body: &[u8]) -> Option<Vec<u8>> {
    match rule.kind {
        Kind::Plain => Some(replace_bytes(body, rule.find.as_bytes(), rule.replace.as_bytes())),
        Kind::Regex => {
            let re = regex::Regex::new(&rule.find).ok()?;
            let text = String::from_utf8_lossy(body);
            Some(re.replace_all(&text, rule.replace.as_str()).into_owned().into_bytes())
        }
        Kind::Json => apply_json(body, &rule.find, &rule.replace),
        Kind::Header | Kind::Query => None,
    }
}

fn replace_bytes(body: &[u8], find: &[u8], replace: &[u8]) -> Vec<u8> {
    if find.is_empty() {
        return body.to_vec();
    }
    let mut out = Vec::with_capacity(body.len());
    let mut i = 0;
    while i < body.len() {
        if body[i..].starts_with(find) {
            out.extend_from_slice(replace);
            i += find.len();
        } else {
            out.push(body[i]);
            i += 1;
        }
    }
    out
}

fn apply_json(body: &[u8], path: &str, replacement: &str) -> Option<Vec<u8>> {
    let mut value: serde_json::Value = serde_json::from_slice(body).ok()?;
    let tokens = tokens(path);
    if tokens.is_empty() {
        return None;
    }
    let last = tokens.len() - 1;
    let mut cursor = &mut value;
    for token in &tokens[..last] {
        cursor = child(cursor, token)?;
    }
    let next = coerce(replacement);
    match &tokens[last] {
        Tok::Index(i) => *cursor.as_array_mut()?.get_mut(*i)? = next,
        Tok::Key(key) => {
            cursor.as_object_mut()?.insert((*key).to_string(), next);
        }
    }
    serde_json::to_vec(&value).ok()
}

enum Tok<'a> {
    Key(&'a str),
    Index(usize),
}

fn tokens(path: &str) -> Vec<Tok<'_>> {
    let mut out = Vec::new();
    for piece in path.split('.') {
        if piece.is_empty() {
            continue;
        }
        let (name, rest) = piece.find('[').map(|at| piece.split_at(at)).unwrap_or((piece, ""));
        if !name.is_empty() {
            out.push(Tok::Key(name));
        }
        for index in rest.split('[').filter(|s| !s.is_empty()) {
            let index = index.trim_end_matches(']');
            if let Ok(n) = index.parse() {
                out.push(Tok::Index(n));
            }
        }
    }
    out
}

fn child<'a>(value: &'a mut serde_json::Value, token: &Tok<'_>) -> Option<&'a mut serde_json::Value> {
    match token {
        Tok::Key(key) => value.get_mut(*key),
        Tok::Index(i) => value.get_mut(*i),
    }
}

fn coerce(text: &str) -> serde_json::Value {
    let trimmed = text.trim();
    if let Ok(n) = trimmed.parse::<i64>() {
        return serde_json::Value::from(n);
    }
    if let Ok(n) = trimmed.parse::<f64>() {
        if trimmed.contains('.') {
            return serde_json::Value::from(n);
        }
    }
    match trimmed {
        "true" => serde_json::Value::Bool(true),
        "false" => serde_json::Value::Bool(false),
        "null" => serde_json::Value::Null,
        _ => serde_json::Value::String(text.to_string()),
    }
}

/// Sets a header (the find string is its name) when a header rule matches.
pub fn apply_headers(rules: &[Rule], direction: &str, host: &str, path: &str, headers: &mut Vec<(String, String)>) -> bool {
    let mut changed = false;
    for rule in rules {
        if rule.kind != Kind::Header || !rule.applies(direction, host, path) {
            continue;
        }
        let name = rule.find.trim();
        if name.is_empty() {
            continue;
        }
        if let Some((_, value)) = headers.iter_mut().find(|(k, _)| k.eq_ignore_ascii_case(name)) {
            if value != &rule.replace {
                *value = rule.replace.clone();
                changed = true;
            }
        } else {
            headers.push((name.to_string(), rule.replace.clone()));
            changed = true;
        }
    }
    changed
}

/// Sets a query parameter on a request path. Adds it when it was not there.
pub fn apply_query(rules: &[Rule], host: &str, path: &str) -> String {
    let mut current = path.to_string();
    for rule in rules {
        if rule.kind != Kind::Query || !rule.applies("request", host, &current) {
            continue;
        }
        current = set_query(&current, rule.find.trim(), &rule.replace);
    }
    current
}

fn set_query(path: &str, name: &str, value: &str) -> String {
    if name.is_empty() {
        return path.to_string();
    }
    let (path, query) = path.split_once('?').unwrap_or((path, ""));
    let mut pairs: Vec<(String, String)> = Vec::new();
    if !query.is_empty() {
        for part in query.split('&') {
            if part.is_empty() {
                continue;
            }
            let (k, v) = part.split_once('=').unwrap_or((part, ""));
            pairs.push((decode(k), decode(v)));
        }
    }
    let mut found = false;
    for (k, v) in &mut pairs {
        if k == name {
            *v = value.to_string();
            found = true;
        }
    }
    if !found {
        pairs.push((name.to_string(), value.to_string()));
    }
    let query: Vec<String> = pairs.iter().map(|(k, v)| format!("{}={}", encode(k), encode(v))).collect();
    if query.is_empty() {
        path.to_string()
    } else {
        format!("{path}?{}", query.join("&"))
    }
}

fn encode(text: &str) -> String {
    let mut out = String::new();
    for byte in text.bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.' | b'~') {
            out.push(byte as char);
        } else {
            out.push_str(&format!("%{byte:02X}"));
        }
    }
    out
}

fn decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::new();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(n) = u8::from_str_radix(&text[i + 1..i + 3], 16) {
                out.push(n);
                i += 3;
                continue;
            }
        }
        if bytes[i] == b'+' {
            out.push(b' ');
        } else {
            out.push(bytes[i]);
        }
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// Whether any body rule would look at this request, so a large body can be left untouched.
pub fn body_rule(rules: &[Rule], direction: &str, host: &str, path: &str) -> bool {
    rules.iter().any(|rule| matches!(rule.kind, Kind::Plain | Kind::Regex | Kind::Json) && rule.applies(direction, host, path))
}

/// Host names a rule asks to intercept, when the host filter is itself a host name.
pub fn extra_hosts(rules: &[Rule]) -> Vec<String> {
    let mut hosts = Vec::new();
    for rule in rules {
        if !rule.enabled {
            continue;
        }
        let host = rule.host.trim();
        if host.starts_with("!=") {
            continue;
        }
        if is_host(host) && !hosts.iter().any(|have: &String| have.eq_ignore_ascii_case(host)) {
            hosts.push(host.to_ascii_lowercase());
        }
    }
    hosts
}

fn is_host(text: &str) -> bool {
    let ok = text.len() > 3
        && text.contains('.')
        && text.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'.' || b == b'-')
        && !text.starts_with('.')
        && !text.ends_with('.');
    ok
}

/// A whole response to send back for one host and path, instead of what the server sent.
/// Written from the flow view when a response is edited. The body is the text that was saved,
/// not the compressed bytes that were on the wire.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Swap {
    pub enabled: bool,
    pub host: String,
    pub path: String,
    pub status: u16,
    pub content_type: String,
    pub body: String,
}

impl Swap {
    pub fn matches(&self, host: &str, path: &str) -> bool {
        self.enabled && self.host.eq_ignore_ascii_case(host) && self.path == path
    }

    /// The HTTP/1.1 message the client is given. Content-encoding is left off: `body` is already plain text.
    pub fn message(&self) -> Vec<u8> {
        let kind = if self.content_type.is_empty() { "text/plain; charset=utf-8" } else { self.content_type.as_str() };
        let mut out = format!("HTTP/1.1 {} OK\r\ncontent-type: {kind}\r\ncontent-length: {}\r\n\r\n", self.status, self.body.len()).into_bytes();
        out.extend_from_slice(self.body.as_bytes());
        out
    }
}

pub fn find_swap<'a>(swaps: &'a [Swap], host: &str, path: &str) -> Option<&'a Swap> {
    swaps.iter().rev().find(|swap| swap.matches(host, path))
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Preset {
    pub name: String,
    pub rules: Vec<Rule>,
    #[serde(default)]
    pub swaps: Vec<Swap>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Book {
    pub rules: Vec<Rule>,
    pub presets: Vec<Preset>,
    #[serde(default)]
    pub swaps: Vec<Swap>,
}

impl Book {
    pub fn load() -> Self {
        let Some(path) = path() else { return Self::default() };
        std::fs::read(path).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default()
    }

    pub fn save(&self) {
        let Some(path) = path() else { return };
        if let (Some(parent), Ok(json)) = (path.parent(), serde_json::to_vec_pretty(self)) {
            let _ = std::fs::create_dir_all(parent);
            let _ = crate::originals::write_atomically(&path, &json);
        }
    }
}

fn path() -> Option<std::path::PathBuf> {
    crate::protection::data_dir().ok().map(|dir| dir.join("proxy.json"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rule(kind: Kind, find: &str, replace: &str) -> Rule {
        Rule { kind, find: find.into(), replace: replace.into(), ..Rule::default() }
    }

    #[test]
    fn text_regex_and_json_run_in_order() {
        let rules = vec![rule(Kind::Plain, "cat", "dog"), rule(Kind::Regex, "d.g", "wolf")];
        let body = apply_body(&rules, "response", "a.example", "/x", b"cat");
        assert_eq!(body, b"wolf");
        let rules = vec![rule(Kind::Json, "item.id", "7")];
        let body = apply_body(&rules, "response", "a.example", "/x", br#"{"item":{"id":1}}"#);
        assert_eq!(body, br#"{"item":{"id":7}}"#);
    }

    #[test]
    fn a_bad_regex_is_skipped() {
        let rules = vec![rule(Kind::Regex, "(", "no"), rule(Kind::Plain, "a", "b")];
        assert_eq!(apply_body(&rules, "request", "h", "/", b"a"), b"b");
    }

    #[test]
    fn host_filter_and_query() {
        let mut made = rule(Kind::Plain, "a", "b");
        made.host = "!=cdn".into();
        assert!(made.applies("request", "assetdelivery.roblox.com", "/"));
        assert!(!made.applies("request", "cdn.example", "/"));
        let rules = vec![rule(Kind::Query, "id", "9")];
        assert_eq!(apply_query(&rules, "h", "/v1?id=1&x=2"), "/v1?id=9&x=2");
        assert_eq!(apply_query(&rules, "h", "/v1"), "/v1?id=9");
    }

    #[test]
    fn an_edited_response_matches_only_its_path() {
        let swap = Swap {
            enabled: true,
            host: "assetdelivery.roblox.com".into(),
            path: "/v1?id=1".into(),
            status: 200,
            content_type: "application/json".into(),
            body: "{\"ok\":true}".into(),
        };
        assert!(find_swap(std::slice::from_ref(&swap), "assetdelivery.roblox.com", "/v1?id=1").is_some());
        assert!(find_swap(std::slice::from_ref(&swap), "AssetDelivery.roblox.com", "/v1?id=1").is_some());
        assert!(find_swap(std::slice::from_ref(&swap), "assetdelivery.roblox.com", "/v1?id=2").is_none());
        let message = swap.message();
        assert!(message.starts_with(b"HTTP/1.1 200 OK\r\n"));
        assert!(message.ends_with(b"{\"ok\":true}"));
        assert!(!message.windows(16).any(|w| w == b"content-encoding"));
    }

    #[test]
    fn only_a_real_host_name_is_intercepted() {
        let mut rule = rule(Kind::Plain, "a", "b");
        rule.host = "thumbnails.roblox.com".into();
        assert_eq!(extra_hosts(&[rule.clone()]), vec!["thumbnails.roblox.com".to_string()]);
        rule.host = "roblox".into();
        assert!(extra_hosts(&[rule]).is_empty());
    }
}
