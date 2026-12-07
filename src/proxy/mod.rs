//! A local proxy for the user's own Roblox client, started from the Lab.
//!
//! Roblox does not trust a substitute certificate, so the proxy does not terminate TLS.
//! It points the asset hosts at this PC, copies the real handshake through to the real
//! server, and decrypts the application data with the secrets the player already holds.
//! Rules saved here (and named presets of them) then change matching requests and responses.
//! Stopping, or the next start after a crash, puts the hosts file back.
//!
//! The hosts file and port 443 need an administrator. The proxy does not close Roblox;
//! Roblox has to be started again after the proxy so it picks up the hosts file.

mod dns;
mod hosts;
mod http;
mod layout;
mod rules;
#[cfg_attr(not(windows), allow(dead_code))]
mod scan;
#[cfg_attr(not(windows), allow(dead_code))]
mod splice;
mod tls;

pub use rules::{Book, Direction, Kind, Preset, Rule, Swap};

/// How much of a body is kept for the flow view. The rest is still forwarded; it is just not shown.
pub const FLOW_BODY: usize = 128 * 1024;
const FLOW_KEEP: usize = 40;

/// Rules and edited responses the running proxy is applying.
pub struct Live {
    pub rules: Vec<Rule>,
    pub swaps: Vec<Swap>,
}

pub type Gate = std::sync::Arc<std::sync::RwLock<Live>>;

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;

/// One request the proxy forwarded, with the bytes kept for the Lab. Bodies stay in memory until they are saved.
#[derive(Clone)]
pub struct Flow {
    pub id: u64,
    pub method: String,
    pub host: String,
    pub path: String,
    pub status: u16,
    pub changed: bool,
    pub request_headers: String,
    pub response_headers: String,
    pub request_body: Vec<u8>,
    pub response_body: Vec<u8>,
    pub request_truncated: bool,
    pub response_truncated: bool,
    pub content_type: String,
}

/// What the flow list is narrowed to. Empty fields match everything.
#[derive(Clone, Default)]
pub struct FlowQuery {
    pub find: String,
    pub method: String,
    pub status: String,
    pub changed_only: bool,
}

impl FlowQuery {
    pub fn matches(&self, method: &str, host: &str, path: &str, status: u16, changed: bool) -> bool {
        if self.changed_only && !changed {
            return false;
        }
        let method_filter = self.method.trim();
        if !method_filter.is_empty() && !method.eq_ignore_ascii_case(method_filter) {
            return false;
        }
        let status_filter = self.status.trim();
        if !status_filter.is_empty() && !status.to_string().starts_with(status_filter) {
            return false;
        }
        let find = self.find.trim().to_ascii_lowercase();
        if find.is_empty() {
            return true;
        }
        format!("https://{host}{path}").to_ascii_lowercase().contains(&find)
    }

    pub fn active(&self) -> bool {
        !self.find.trim().is_empty() || !self.method.trim().is_empty() || !self.status.trim().is_empty() || self.changed_only
    }
}

/// A row in the flow list. The bodies stay in [`Note::flow`] until that row is opened.
#[derive(Clone)]
pub struct FlowRow {
    pub id: u64,
    pub method: String,
    pub host: String,
    pub path: String,
    pub status: u16,
    pub changed: bool,
}

/// Text the flow view can show, or a binary body it should not pretend is text.
pub struct Shown {
    pub text: String,
    pub binary: bool,
}

impl Flow {
    pub fn request_view(&self) -> Shown {
        show_body(&self.request_headers, &self.request_body)
    }

    pub fn response_view(&self) -> Shown {
        show_body(&self.response_headers, &self.response_body)
    }

    /// The response as text when it decodes, otherwise the kept bytes as base64.
    pub fn copy_response(&self) -> String {
        let shown = self.response_view();
        if shown.binary {
            return encode_base64(&self.response_body);
        }
        // Length and compression describe the wire body. The copy is the decoded text, so those two headers would be wrong on it.
        let headers = self
            .response_headers
            .lines()
            .filter(|line| {
                !line
                    .split_once(':')
                    .is_some_and(|(key, _)| key.trim().eq_ignore_ascii_case("content-encoding") || key.trim().eq_ignore_ascii_case("content-length"))
            })
            .collect::<Vec<_>>()
            .join("\n");
        format!("{headers}\n\n{}", shown.text)
    }
}

/// One flow as it is written to a file: the URL, both headers, and both bodies.
#[derive(serde::Serialize)]
struct SavedBody {
    binary: bool,
    truncated: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    text: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    base64: Option<String>,
}

#[derive(serde::Serialize)]
struct SavedFlow {
    url: String,
    method: String,
    status: u16,
    changed: bool,
    content_type: String,
    request_headers: String,
    response_headers: String,
    request: SavedBody,
    response: SavedBody,
    #[serde(skip_serializing_if = "Option::is_none")]
    edited_response: Option<String>,
}

fn saved_body(headers: &str, body: &[u8], truncated: bool) -> SavedBody {
    let shown = show_body(headers, body);
    if shown.binary {
        SavedBody { binary: true, truncated, text: None, base64: Some(encode_base64(body)) }
    } else {
        SavedBody { binary: false, truncated, text: Some(shown.text), base64: None }
    }
}

fn url_of(host: &str, path: &str) -> String {
    if path.starts_with("https://") || path.starts_with("http://") {
        path.to_string()
    } else if path.starts_with('/') {
        format!("https://{host}{path}")
    } else {
        format!("https://{host}/{path}")
    }
}

/// JSON for every flow, oldest first. `edits` is the response box for a flow that was changed and not yet served.
pub fn flows_json(flows: &[Flow], edits: &[(u64, String)]) -> Result<Vec<u8>, serde_json::Error> {
    let saved: Vec<SavedFlow> = flows
        .iter()
        .map(|flow| {
            let decoded = flow.response_view().text;
            let edited = edits.iter().find(|(id, text)| *id == flow.id && text != &decoded).map(|(_, text)| text.clone());
            SavedFlow {
                url: url_of(&flow.host, &flow.path),
                method: flow.method.clone(),
                status: flow.status,
                changed: flow.changed,
                content_type: flow.content_type.clone(),
                request_headers: flow.request_headers.clone(),
                response_headers: flow.response_headers.clone(),
                request: saved_body(&flow.request_headers, &flow.request_body, flow.request_truncated),
                response: saved_body(&flow.response_headers, &flow.response_body, flow.response_truncated),
                edited_response: edited,
            }
        })
        .collect();
    serde_json::to_vec_pretty(&saved)
}

/// What the Lab shows while the proxy is up. Bodies are kept here, not written to disk.
pub struct Note {
    lines: Mutex<Vec<String>>,
    flows: Mutex<Vec<Flow>>,
    next_id: AtomicU64,
    requests: AtomicU64,
    changed: AtomicU64,
}

impl Note {
    pub fn new() -> Self {
        Self {
            lines: Mutex::new(Vec::new()),
            flows: Mutex::new(Vec::new()),
            next_id: AtomicU64::new(1),
            requests: AtomicU64::new(0),
            changed: AtomicU64::new(0),
        }
    }

    pub fn push(&self, line: String) {
        let Ok(mut lines) = self.lines.lock() else { return };
        lines.push(line);
        if lines.len() > 40 {
            lines.remove(0);
        }
    }

    pub fn lines(&self) -> Vec<String> {
        self.lines.lock().map(|l| l.clone()).unwrap_or_default()
    }

    pub fn record(&self, mut flow: Flow) {
        self.requests.fetch_add(1, Ordering::Relaxed);
        if flow.changed {
            self.changed.fetch_add(1, Ordering::Relaxed);
        }
        flow.id = self.next_id.fetch_add(1, Ordering::Relaxed);
        let Ok(mut flows) = self.flows.lock() else { return };
        flows.push(flow);
        if flows.len() > FLOW_KEEP {
            let extra = flows.len() - FLOW_KEEP;
            flows.drain(..extra);
        }
    }

    pub fn rows(&self) -> Vec<FlowRow> {
        let Ok(flows) = self.flows.lock() else { return Vec::new() };
        flows
            .iter()
            .rev()
            .map(|flow| FlowRow {
                id: flow.id,
                method: flow.method.clone(),
                host: flow.host.clone(),
                path: flow.path.clone(),
                status: flow.status,
                changed: flow.changed,
            })
            .collect()
    }

    pub fn all(&self) -> Vec<Flow> {
        self.flows.lock().map(|flows| flows.clone()).unwrap_or_default()
    }

    pub fn flow(&self, id: u64) -> Option<Flow> {
        self.flows.lock().ok()?.iter().find(|flow| flow.id == id).cloned()
    }

    pub fn clear_flows(&self) {
        if let Ok(mut flows) = self.flows.lock() {
            flows.clear();
        }
    }

    pub fn requests(&self) -> u64 {
        self.requests.load(Ordering::Relaxed)
    }

    pub fn changed(&self) -> u64 {
        self.changed.load(Ordering::Relaxed)
    }
}

/// A proxy that is listening. Dropping it, or [`Running::stop`], puts the hosts file back.
pub struct Running {
    stop: Arc<AtomicBool>,
    live: Gate,
    note: Arc<Note>,
    thread: Option<JoinHandle<()>>,
}

impl Running {
    pub fn set_live(&self, rules: Vec<Rule>, swaps: Vec<Swap>) {
        if let Ok(mut slot) = self.live.write() {
            *slot = Live { rules, swaps };
        }
    }

    pub fn note(&self) -> &Note {
        &self.note
    }

    pub fn stop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

impl Drop for Running {
    fn drop(&mut self) {
        self.stop();
    }
}

/// Listens on port 443 and points Roblox's asset hosts at this PC. Fails when the hosts
/// file or the port cannot be taken, which is what happens when rbxcache is not an administrator.
pub fn start(rules: Vec<Rule>, swaps: Vec<Swap>, note: Arc<Note>) -> Result<Running, String> {
    #[cfg(not(windows))]
    {
        let _ = (rules, swaps, note);
        Err("The proxy runs on Windows.".into())
    }
    #[cfg(windows)]
    {
        let (tx, rx) = std::sync::mpsc::channel();
        let stop = Arc::new(AtomicBool::new(false));
        let live = Arc::new(std::sync::RwLock::new(Live { rules, swaps }));
        let thread = {
            let stop = stop.clone();
            let live = live.clone();
            let note = note.clone();
            std::thread::spawn(move || {
                serve(&live, &note, &stop, tx);
                hosts::clear();
            })
        };
        match rx.recv_timeout(std::time::Duration::from_secs(20)) {
            Ok(Ok(())) => Ok(Running { stop, live, note, thread: Some(thread) }),
            Ok(Err(e)) => {
                stop.store(true, Ordering::Relaxed);
                let _ = thread.join();
                Err(e)
            }
            Err(_) => {
                stop.store(true, Ordering::Relaxed);
                let _ = thread.join();
                Err("The proxy did not start in time.".into())
            }
        }
    }
}

#[cfg(windows)]
fn serve(live: &Gate, note: &Arc<Note>, stop: &Arc<AtomicBool>, ready: std::sync::mpsc::Sender<Result<(), String>>) {
    let extra = rules::extra_hosts(&live.read().unwrap_or_else(|e| e.into_inner()).rules);
    let names = hosts::targets(&extra);
    let mut addresses = std::collections::HashMap::new();
    for name in &names {
        match dns::resolve(name) {
            Ok(ip) => {
                addresses.insert(name.clone(), ip);
            }
            Err(e) => {
                if hosts::BASE.contains(&name.as_str()) {
                    let _ = ready.send(Err(e));
                    return;
                }
                note.push(format!("{name} was left out ({e})"));
            }
        }
    }
    let rt = match tokio::runtime::Builder::new_multi_thread().enable_all().worker_threads(4).build() {
        Ok(rt) => rt,
        Err(e) => {
            let _ = ready.send(Err(e.to_string()));
            return;
        }
    };
    let ready_in = ready.clone();
    let result: Result<(), String> = rt.block_on(async move {
        let v4 = tokio::net::TcpListener::bind("127.0.0.1:443")
            .await
            .map_err(|_| "Port 443 is in use, or rbxcache is not running as administrator.".to_string())?;
        let v6 = tokio::net::TcpListener::bind("[::1]:443").await.ok();
        hosts::install(&addresses.keys().cloned().collect::<Vec<_>>(), v6.is_some())?;
        note.push("Listening. Start Roblox again so it uses the proxy.".into());
        let _ = ready_in.send(Ok(()));
        // Tell `start` the proxy is up, then keep serving until stop.
        let addresses = Arc::new(addresses);
        loop {
            if stop.load(std::sync::atomic::Ordering::Relaxed) {
                break;
            }
            let accepted = if let Some(v6) = &v6 {
                tokio::select! {
                    r = v4.accept() => r,
                    r = v6.accept() => r,
                    _ = tokio::time::sleep(std::time::Duration::from_millis(200)) => continue,
                }
            } else {
                tokio::select! {
                    r = v4.accept() => r,
                    _ = tokio::time::sleep(std::time::Duration::from_millis(200)) => continue,
                }
            };
            let Ok((stream, _)) = accepted else { continue };
            let (addresses, live, note, stop) = (addresses.clone(), live.clone(), note.clone(), stop.clone());
            tokio::spawn(splice::accept(stream, addresses, live, note, stop));
        }
        Ok(())
    });
    if let Err(e) = result {
        let _ = ready.send(Err(e));
    }
}

/// Removes this app's hosts lines. Called at startup so a crash does not leave Roblox pointed
/// at a proxy that is no longer there.
pub fn clear_stale() {
    hosts::clear();
}

/// The body as text. Compressed text is inflated first, so the editor shows what the server meant.
pub fn show_body(headers: &str, body: &[u8]) -> Shown {
    let decoded = decode_body(headers, body);
    match String::from_utf8(decoded) {
        Ok(text) if !text.chars().any(|c| c == '\0') => Shown { text, binary: false },
        _ => Shown { text: String::new(), binary: true },
    }
}

fn header_is(headers: &str, name: &str, needle: &str) -> bool {
    headers.lines().any(|line| {
        line.split_once(':').is_some_and(|(key, value)| key.trim().eq_ignore_ascii_case(name) && value.to_ascii_lowercase().contains(needle))
    })
}

fn decode_body(headers: &str, body: &[u8]) -> Vec<u8> {
    if header_is(headers, "content-encoding", "gzip") || body.starts_with(&[0x1f, 0x8b]) {
        let mut out = Vec::new();
        if std::io::Read::read_to_end(&mut flate2::read::GzDecoder::new(body), &mut out).is_ok() {
            return out;
        }
    }
    if header_is(headers, "content-encoding", "zstd") || body.starts_with(&[0x28, 0xb5, 0x2f, 0xfd]) {
        if let Ok(mut decoder) = ruzstd::decoding::StreamingDecoder::new(body) {
            let mut out = Vec::new();
            if std::io::Read::read_to_end(&mut decoder, &mut out).is_ok() {
                return out;
            }
        }
    }
    body.to_vec()
}

pub fn encode_base64(data: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::new();
    let mut index = 0;
    while index + 3 <= data.len() {
        let n = (u32::from(data[index]) << 16) | (u32::from(data[index + 1]) << 8) | u32::from(data[index + 2]);
        for shift in [18, 12, 6, 0] {
            out.push(TABLE[((n >> shift) & 63) as usize] as char);
        }
        index += 3;
    }
    let rest = &data[index..];
    if rest.len() == 1 {
        let n = u32::from(rest[0]) << 16;
        out.push(TABLE[((n >> 18) & 63) as usize] as char);
        out.push(TABLE[((n >> 12) & 63) as usize] as char);
        out.push('=');
        out.push('=');
    } else if rest.len() == 2 {
        let n = (u32::from(rest[0]) << 16) | (u32::from(rest[1]) << 8);
        out.push(TABLE[((n >> 18) & 63) as usize] as char);
        out.push(TABLE[((n >> 12) & 63) as usize] as char);
        out.push(TABLE[((n >> 6) & 63) as usize] as char);
        out.push('=');
    }
    out
}

pub fn content_type_of(headers: &str) -> String {
    headers
        .lines()
        .find_map(|line| {
            line.split_once(':').and_then(|(key, value)| key.trim().eq_ignore_ascii_case("content-type").then(|| value.trim().to_string()))
        })
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn flow(body: Vec<u8>) -> Flow {
        Flow {
            id: 0,
            method: "GET".into(),
            host: "h".into(),
            path: "/".into(),
            status: 200,
            changed: false,
            request_headers: String::new(),
            response_headers: "content-type: application/json".into(),
            request_body: Vec::new(),
            response_body: body,
            request_truncated: false,
            response_truncated: false,
            content_type: "application/json".into(),
        }
    }

    #[test]
    fn a_flow_keeps_the_newest_and_shows_text() {
        let note = Note::new();
        for i in 0..45 {
            note.record(flow(format!("{i}").into_bytes()));
        }
        let rows = note.rows();
        assert_eq!(rows.len(), FLOW_KEEP);
        assert_eq!(rows[0].id, 45);
        let kept = note.flow(45).unwrap();
        assert_eq!(kept.response_view().text, "44");
        assert_eq!(kept.copy_response(), "content-type: application/json\n\n44");
        assert_eq!(encode_base64(b"hello"), "aGVsbG8=");
    }

    #[test]
    fn a_saved_file_has_the_url_and_both_bodies() {
        let mut one = flow(br#"{"ok":true}"#.to_vec());
        one.id = 3;
        one.method = "POST".into();
        one.host = "assetdelivery.roblox.com".into();
        one.path = "/v1?id=1".into();
        one.request_headers = "content-type: application/json".into();
        one.request_body = b"{}".to_vec();
        let json = flows_json(&[one], &[(3, r#"{"ok":false}"#.into())]).unwrap();
        let value: serde_json::Value = serde_json::from_slice(&json).unwrap();
        assert_eq!(value[0]["url"], "https://assetdelivery.roblox.com/v1?id=1");
        assert_eq!(value[0]["method"], "POST");
        assert_eq!(value[0]["request"]["text"], "{}");
        assert_eq!(value[0]["response"]["text"], r#"{"ok":true}"#);
        assert_eq!(value[0]["edited_response"], r#"{"ok":false}"#);
    }

    #[test]
    fn a_url_filter_drops_the_other_rows() {
        let query =
            FlowQuery { find: "https://assetdelivery.roblox.com/v1?id=9".into(), method: "get".into(), status: "2".into(), changed_only: false };
        assert!(query.matches("GET", "assetdelivery.roblox.com", "/v1?id=9", 200, false));
        assert!(!query.matches("POST", "assetdelivery.roblox.com", "/v1?id=9", 200, false));
        assert!(!query.matches("GET", "assetdelivery.roblox.com", "/v1?id=8", 200, false));
        assert!(!query.matches("GET", "assetdelivery.roblox.com", "/v1?id=9", 404, false));
        let changed = FlowQuery { changed_only: true, ..FlowQuery::default() };
        assert!(changed.matches("GET", "h", "/", 200, true));
        assert!(!changed.matches("GET", "h", "/", 200, false));
    }

    #[test]
    fn gzip_text_is_shown_inflated() {
        let mut encoder = flate2::write::GzEncoder::new(Vec::new(), flate2::Compression::default());
        std::io::Write::write_all(&mut encoder, br#"{"a":1}"#).unwrap();
        let gzip = encoder.finish().unwrap();
        let shown = show_body("content-encoding: gzip", &gzip);
        assert!(!shown.binary);
        assert_eq!(shown.text, r#"{"a":1}"#);
    }
}
