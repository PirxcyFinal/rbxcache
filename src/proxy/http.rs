//! HTTP on a connection that is already decrypted.
//!
//! Roblox speaks HTTP/2 when the server offers it, and HTTP/1.1 otherwise. The handshake
//! chose which, so both directions of one connection are the same. Bodies are changed only
//! when a rule matches; everything else is copied through, compression included. A body over
//! 8 MiB is copied through without a rule, so a texture does not have to sit in memory.

use std::io;
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll};

use bytes::Bytes;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt, ReadBuf};
use tokio::sync::mpsc;

use super::rules::{self, Rule};
use super::{Flow, Gate, Note};

const MAX_BODY: usize = 8 * 1024 * 1024;
const PREFACE: &[u8] = b"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n";

pub struct End {
    rx: mpsc::Receiver<Bytes>,
    buf: Bytes,
    tx: mpsc::UnboundedSender<Bytes>,
}

impl End {
    pub fn new(rx: mpsc::Receiver<Bytes>, tx: mpsc::UnboundedSender<Bytes>) -> Self {
        Self { rx, buf: Bytes::new(), tx }
    }
}

impl AsyncRead for End {
    fn poll_read(self: Pin<&mut Self>, cx: &mut Context<'_>, out: &mut ReadBuf<'_>) -> Poll<io::Result<()>> {
        let this = self.get_mut();
        if this.buf.is_empty() {
            match Pin::new(&mut this.rx).poll_recv(cx) {
                Poll::Ready(Some(buf)) => this.buf = buf,
                Poll::Ready(None) => return Poll::Ready(Ok(())),
                Poll::Pending => return Poll::Pending,
            }
        }
        let n = this.buf.len().min(out.remaining());
        out.put_slice(&this.buf[..n]);
        this.buf = this.buf.slice(n..);
        Poll::Ready(Ok(()))
    }
}

impl AsyncWrite for End {
    fn poll_write(self: Pin<&mut Self>, _cx: &mut Context<'_>, data: &[u8]) -> Poll<io::Result<usize>> {
        match self.tx.send(Bytes::copy_from_slice(data)) {
            Ok(()) => Poll::Ready(Ok(data.len())),
            Err(_) => Poll::Ready(Err(io::Error::new(io::ErrorKind::BrokenPipe, "proxy closed"))),
        }
    }

    fn poll_flush(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        Poll::Ready(Ok(()))
    }

    fn poll_shutdown(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        Poll::Ready(Ok(()))
    }
}

struct Prefixed<T> {
    prefix: Vec<u8>,
    at: usize,
    inner: T,
}

impl<T: AsyncRead + Unpin> AsyncRead for Prefixed<T> {
    fn poll_read(self: Pin<&mut Self>, cx: &mut Context<'_>, out: &mut ReadBuf<'_>) -> Poll<io::Result<()>> {
        let this = self.get_mut();
        if this.at < this.prefix.len() {
            let n = (this.prefix.len() - this.at).min(out.remaining());
            out.put_slice(&this.prefix[this.at..this.at + n]);
            this.at += n;
            return Poll::Ready(Ok(()));
        }
        Pin::new(&mut this.inner).poll_read(cx, out)
    }
}

impl<T: AsyncWrite + Unpin> AsyncWrite for Prefixed<T> {
    fn poll_write(self: Pin<&mut Self>, cx: &mut Context<'_>, data: &[u8]) -> Poll<io::Result<usize>> {
        Pin::new(&mut self.get_mut().inner).poll_write(cx, data)
    }
    fn poll_flush(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        Pin::new(&mut self.get_mut().inner).poll_flush(cx)
    }
    fn poll_shutdown(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        Pin::new(&mut self.get_mut().inner).poll_shutdown(cx)
    }
}

pub async fn run(client: End, upstream: End, host: String, live: Gate, note: Arc<Note>) -> io::Result<()> {
    let mut prefix = vec![0; PREFACE.len()];
    let mut client = client;
    let n = read_at_least(&mut client, &mut prefix).await?;
    prefix.truncate(n);
    let client = Prefixed { prefix: prefix.clone(), at: 0, inner: client };
    if prefix.starts_with(PREFACE) {
        h2(client, upstream, host, live, note).await
    } else {
        h1(client, upstream, host, live, note).await
    }
}

async fn read_at_least(r: &mut End, buf: &mut [u8]) -> io::Result<usize> {
    let mut got = 0;
    while got < 3 {
        let n = r.read(&mut buf[got..]).await?;
        if n == 0 {
            return Ok(got);
        }
        got += n;
    }
    // The HTTP/2 preface contains a blank line, so it has to be read whole before it is recognised.
    if buf[..got].starts_with(b"PRI") {
        while got < buf.len() {
            let n = r.read(&mut buf[got..]).await?;
            if n == 0 {
                break;
            }
            got += n;
        }
    }
    Ok(got)
}

async fn h1<C, U>(mut client: C, mut upstream: U, host: String, live: Gate, note: Arc<Note>) -> io::Result<()>
where
    C: AsyncRead + AsyncWrite + Unpin,
    U: AsyncRead + AsyncWrite + Unpin,
{
    loop {
        let Some(req) = read_head(&mut client).await? else { break };
        let (method, original_path) = request_target(&req.line);
        let (list, swap) = {
            let live = live.read().unwrap_or_else(|e| e.into_inner());
            let swap = rules::find_swap(&live.swaps, &host, &original_path).cloned();
            (live.rules.clone(), swap)
        };
        let path = rules::apply_query(&list, &host, &original_path);
        let mut headers = req.headers.clone();
        let headers_changed = rules::apply_headers(&list, "request", &host, &path, &mut headers);
        let modify = rules::body_rule(&list, "request", &host, &path);
        let mut changed = false;
        let (request_body, request_truncated, response) = if let Some(len) = content_length(&req.headers) {
            if len > MAX_BODY || !modify && !headers_changed && path_unchanged(&req.line, &path) {
                upstream.write_all(&req.raw).await?;
                let kept = copy_keep(&mut client, &mut upstream, len).await?;
                let response = read_response(&mut upstream, &host, &path, &list).await?;
                (kept, len > super::FLOW_BODY, response)
            } else {
                let mut body = vec![0; len];
                client.read_exact(&mut body).await?;
                let original = body.clone();
                let (body, did) = rewrite(&list, "request", &host, &path, &headers, body);
                changed = did;
                if did || headers_changed || !path_unchanged(&req.line, &path) {
                    write_message(&mut upstream, &retarget(&req.line, &path), &headers, &body, did).await?;
                } else {
                    upstream.write_all(&req.raw).await?;
                    upstream.write_all(&original).await?;
                }
                let response = read_response(&mut upstream, &host, &path, &list).await?;
                let (kept, truncated) = clip(&body);
                (kept, truncated, response)
            }
        } else if chunked(&req.headers) {
            let body = read_chunked(&mut client).await?;
            let original = body.clone();
            let (body, did) = rewrite(&list, "request", &host, &path, &headers, body);
            changed = did;
            if did || headers_changed || !path_unchanged(&req.line, &path) {
                write_message(&mut upstream, &retarget(&req.line, &path), &headers, &body, did).await?;
            } else {
                // The chunked bytes were decoded, so they go back with a length instead of the raw chunks.
                write_message(&mut upstream, &retarget(&req.line, &path), &headers, &original, false).await?;
            }
            let response = read_response(&mut upstream, &host, &path, &list).await?;
            let (kept, truncated) = clip(&body);
            (kept, truncated, response)
        } else {
            upstream.write_all(&req.raw).await?;
            let response = read_response(&mut upstream, &host, &path, &list).await?;
            (Vec::new(), false, response)
        };
        let (response_headers, response_body, response_truncated, status, sent) = if let Some(swap) = &swap {
            let message = swap.message();
            let (headers, body) = split_message(&message);
            (headers, body, false, swap.status, message)
        } else {
            let (headers, body) = split_message(&response);
            let status = status_of(&headers);
            let (body, truncated) = clip(&body);
            (headers, body, truncated, status, response)
        };
        let content_type = super::content_type_of(&response_headers);
        note.record(Flow {
            id: 0,
            method,
            host: host.clone(),
            path: original_path,
            status,
            changed: changed || headers_changed || swap.is_some(),
            request_headers: format_headers(&req.headers),
            response_headers,
            request_body,
            response_body,
            request_truncated,
            response_truncated,
            content_type,
        });
        client.write_all(&sent).await?;
        if closes(&req.headers) {
            break;
        }
    }
    Ok(())
}

struct Head {
    raw: Vec<u8>,
    line: String,
    headers: Vec<(String, String)>,
}

async fn read_head<R: AsyncRead + Unpin>(r: &mut R) -> io::Result<Option<Head>> {
    let mut raw = Vec::new();
    let mut buf = [0u8; 1];
    loop {
        if r.read(&mut buf).await? == 0 {
            return Ok(if raw.is_empty() { None } else { return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "headers")) });
        }
        raw.push(buf[0]);
        if raw.len() >= 4 && &raw[raw.len() - 4..] == b"\r\n\r\n" {
            break;
        }
        if raw.len() > 64 * 1024 {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "headers too large"));
        }
    }
    let text = String::from_utf8_lossy(&raw);
    let mut lines = text.split("\r\n");
    let line = lines.next().unwrap_or("").to_string();
    if line.is_empty() {
        return Ok(None);
    }
    let mut headers = Vec::new();
    for header in lines {
        if header.is_empty() {
            break;
        }
        if let Some((name, value)) = header.split_once(':') {
            headers.push((name.trim().to_string(), value.trim().to_string()));
        }
    }
    Ok(Some(Head { raw, line, headers }))
}

fn request_target(line: &str) -> (String, String) {
    let mut parts = line.split_whitespace();
    let method = parts.next().unwrap_or("GET").to_string();
    let path = parts.next().unwrap_or("/").to_string();
    (method, path)
}

fn path_unchanged(line: &str, path: &str) -> bool {
    request_target(line).1 == path
}

fn retarget(line: &str, path: &str) -> String {
    let mut parts = line.split_whitespace();
    let method = parts.next().unwrap_or("GET");
    let version = parts.nth(1).unwrap_or("HTTP/1.1");
    format!("{method} {path} {version}")
}

fn content_length(headers: &[(String, String)]) -> Option<usize> {
    headers.iter().find(|(k, _)| k.eq_ignore_ascii_case("content-length")).and_then(|(_, v)| v.parse().ok())
}

fn chunked(headers: &[(String, String)]) -> bool {
    headers.iter().any(|(k, v)| k.eq_ignore_ascii_case("transfer-encoding") && v.to_ascii_lowercase().contains("chunked"))
}

fn closes(headers: &[(String, String)]) -> bool {
    headers.iter().any(|(k, v)| k.eq_ignore_ascii_case("connection") && v.eq_ignore_ascii_case("close"))
}

fn hop(name: &str) -> bool {
    matches!(name.to_ascii_lowercase().as_str(), "connection" | "keep-alive" | "proxy-connection" | "transfer-encoding" | "upgrade" | "te")
}

async fn copy_keep<R: AsyncRead + Unpin, W: AsyncWrite + Unpin>(r: &mut R, w: &mut W, mut left: usize) -> io::Result<Vec<u8>> {
    let mut buf = [0u8; 16384];
    let mut kept = Vec::new();
    while left > 0 {
        let take = left.min(buf.len());
        let n = r.read(&mut buf[..take]).await?;
        if n == 0 {
            return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "body"));
        }
        w.write_all(&buf[..n]).await?;
        if kept.len() < super::FLOW_BODY {
            let room = super::FLOW_BODY - kept.len();
            kept.extend_from_slice(&buf[..n.min(room)]);
        }
        left -= n;
    }
    Ok(kept)
}

fn clip(body: &[u8]) -> (Vec<u8>, bool) {
    if body.len() > super::FLOW_BODY {
        (body[..super::FLOW_BODY].to_vec(), true)
    } else {
        (body.to_vec(), false)
    }
}

fn split_message(raw: &[u8]) -> (String, Vec<u8>) {
    match raw.windows(4).position(|mark| mark == b"\r\n\r\n") {
        Some(at) => (String::from_utf8_lossy(&raw[..at]).into_owned(), raw[at + 4..].to_vec()),
        None => (String::from_utf8_lossy(raw).into_owned(), Vec::new()),
    }
}

fn status_of(headers: &str) -> u16 {
    headers.split_whitespace().nth(1).and_then(|s| s.parse().ok()).unwrap_or(0)
}

fn format_headers(headers: &[(String, String)]) -> String {
    headers.iter().map(|(name, value)| format!("{name}: {value}")).collect::<Vec<_>>().join("\n")
}

async fn read_chunked<R: AsyncRead + Unpin>(r: &mut R) -> io::Result<Vec<u8>> {
    let mut out = Vec::new();
    loop {
        let line = read_line(r).await?;
        let size = usize::from_str_radix(line.split(';').next().unwrap_or("").trim(), 16)
            .map_err(|_| io::Error::new(io::ErrorKind::InvalidData, "chunk"))?;
        if size == 0 {
            let _ = read_line(r).await;
            break;
        }
        if out.len().saturating_add(size) > MAX_BODY {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "chunked body is over 8 MiB"));
        }
        let mut chunk = vec![0; size];
        r.read_exact(&mut chunk).await?;
        out.extend(chunk);
        let mut crlf = [0; 2];
        r.read_exact(&mut crlf).await?;
    }
    Ok(out)
}

async fn read_line<R: AsyncRead + Unpin>(r: &mut R) -> io::Result<String> {
    let mut raw = Vec::new();
    let mut buf = [0u8; 1];
    loop {
        if r.read(&mut buf).await? == 0 {
            break;
        }
        if buf[0] == b'\n' {
            break;
        }
        if buf[0] != b'\r' {
            raw.push(buf[0]);
        }
        if raw.len() > 4096 {
            break;
        }
    }
    Ok(String::from_utf8_lossy(&raw).into_owned())
}

fn rewrite(rules: &[Rule], direction: &str, host: &str, path: &str, headers: &[(String, String)], body: Vec<u8>) -> (Vec<u8>, bool) {
    if !rules::body_rule(rules, direction, host, path) || body.is_empty() {
        return (body, false);
    }
    let plain = inflate(headers, &body).unwrap_or(body.clone());
    let next = rules::apply_body(rules, direction, host, path, &plain);
    if next == plain {
        (body, false)
    } else {
        (next, true)
    }
}

fn inflate(headers: &[(String, String)], body: &[u8]) -> Option<Vec<u8>> {
    let enc = headers.iter().find(|(k, _)| k.eq_ignore_ascii_case("content-encoding")).map(|(_, v)| v.to_ascii_lowercase()).unwrap_or_default();
    let mut out = Vec::new();
    if enc.contains("gzip") {
        std::io::Read::read_to_end(&mut flate2::read::GzDecoder::new(body), &mut out).ok()?;
        return Some(out);
    }
    if enc.contains("zstd") {
        std::io::Read::read_to_end(&mut ruzstd::decoding::StreamingDecoder::new(body).ok()?, &mut out).ok()?;
        return Some(out);
    }
    None
}

async fn write_message<W: AsyncWrite + Unpin>(
    w: &mut W,
    line: &str,
    headers: &[(String, String)],
    body: &[u8],
    drop_encoding: bool,
) -> io::Result<()> {
    let mut out = format!("{line}\r\n").into_bytes();
    for (name, value) in headers {
        if hop(name) || name.eq_ignore_ascii_case("content-length") || (drop_encoding && name.eq_ignore_ascii_case("content-encoding")) {
            continue;
        }
        out.extend(format!("{name}: {value}\r\n").into_bytes());
    }
    out.extend(format!("content-length: {}\r\n\r\n", body.len()).into_bytes());
    out.extend_from_slice(body);
    w.write_all(&out).await
}

async fn read_response<R>(upstream: &mut R, host: &str, path: &str, rules: &[Rule]) -> io::Result<Vec<u8>>
where
    R: AsyncRead + AsyncWrite + Unpin,
{
    let Some(head) = read_head(upstream).await? else {
        return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "response"));
    };
    let modify = rules::body_rule(rules, "response", host, path);
    let mut headers = head.headers.clone();
    let headers_changed = rules::apply_headers(rules, "response", host, path, &mut headers);
    let (body, changed) = if let Some(len) = content_length(&head.headers) {
        if len > MAX_BODY || (!modify && !headers_changed) {
            let mut raw = head.raw.clone();
            let mut rest = vec![0; len];
            upstream.read_exact(&mut rest).await?;
            raw.extend(rest);
            return Ok(raw);
        }
        let mut body = vec![0; len];
        upstream.read_exact(&mut body).await?;
        rewrite(rules, "response", host, path, &headers, body)
    } else if chunked(&head.headers) {
        let body = read_chunked(upstream).await?;
        rewrite(rules, "response", host, path, &headers, body)
    } else {
        return Ok(head.raw);
    };
    let mut message = Vec::new();
    write_message(&mut message, &head.line, &headers, &body, changed).await?;
    Ok(message)
}

async fn h2<C, U>(client: C, upstream: U, host: String, live: Gate, note: Arc<Note>) -> io::Result<()>
where
    C: AsyncRead + AsyncWrite + Unpin + Send + 'static,
    U: AsyncRead + AsyncWrite + Unpin + Send + 'static,
{
    let mut incoming = h2::server::Builder::new()
        .initial_window_size(2 * 1024 * 1024)
        .initial_connection_window_size(16 * 1024 * 1024)
        .handshake(client)
        .await
        .map_err(|e| io::Error::other(e.to_string()))?;
    let (outgoing, connection) = h2::client::Builder::new()
        .initial_window_size(2 * 1024 * 1024)
        .initial_connection_window_size(16 * 1024 * 1024)
        .handshake(upstream)
        .await
        .map_err(|e| io::Error::other(e.to_string()))?;
    tokio::spawn(async move {
        let _ = connection.await;
    });
    while let Some(request) = incoming.accept().await {
        let (request, respond) = request.map_err(|e| io::Error::other(e.to_string()))?;
        let (send, host, live, note) = (outgoing.clone(), host.clone(), live.clone(), note.clone());
        tokio::spawn(async move {
            if let Err(e) = one_h2(request, respond, send, &host, &live, &note).await {
                note.push(format!("{host} {e}"));
            }
        });
    }
    Ok(())
}

async fn one_h2(
    request: http::Request<h2::RecvStream>,
    mut respond: h2::server::SendResponse<Bytes>,
    mut send: h2::client::SendRequest<Bytes>,
    host: &str,
    live: &Gate,
    note: &Note,
) -> io::Result<()> {
    let (parts, mut body) = request.into_parts();
    let method = parts.method.as_str().to_string();
    let original_path = parts.uri.path_and_query().map(|p| p.as_str().to_string()).unwrap_or_else(|| "/".into());
    let request_headers = format_headers(&header_list(&parts.headers));
    let (list, swap) = {
        let live = live.read().unwrap_or_else(|e| e.into_inner());
        let swap = rules::find_swap(&live.swaps, host, &original_path).cloned();
        (live.rules.clone(), swap)
    };
    let path = rules::apply_query(&list, host, &original_path);
    let mut headers = header_list(&parts.headers);
    let headers_changed = rules::apply_headers(&list, "request", host, &path, &mut headers);
    let modify = rules::body_rule(&list, "request", host, &path);
    let mut builder = http::Request::builder().method(method.as_str()).uri(format!("https://{host}{path}"));
    for (name, value) in &headers {
        if hop(name) || name.eq_ignore_ascii_case("host") || name.eq_ignore_ascii_case("content-length") {
            continue;
        }
        builder = builder.header(name, value);
    }
    let request = builder.body(()).map_err(|e| io::Error::other(e.to_string()))?;
    let (response, mut out) = send.send_request(request, false).map_err(|e| io::Error::other(e.to_string()))?;
    let mut changed = headers_changed;
    let (request_body, request_truncated) = if modify {
        let data = read_h2_body(&mut body, true).await?;
        let (data, did) = rewrite(&list, "request", host, &path, &headers, data);
        changed |= did;
        let (kept, truncated) = clip(&data);
        out.send_data(Bytes::from(data), true).map_err(|e| io::Error::other(e.to_string()))?;
        (kept, truncated)
    } else {
        pipe_h2(&mut body, &mut out).await?
    };
    let response = response.await.map_err(|e| io::Error::other(e.to_string()))?;
    let status = response.status();
    let (resp_parts, mut resp_body) = response.into_parts();
    let mut resp_headers = header_list(&resp_parts.headers);
    let response_headers_changed = rules::apply_headers(&list, "response", host, &path, &mut resp_headers);
    let modify = rules::body_rule(&list, "response", host, &path);
    if let Some(swap) = &swap {
        drain_h2(&mut resp_body).await?;
        let response = http::Response::builder()
            .status(swap.status)
            .header("content-type", if swap.content_type.is_empty() { "text/plain; charset=utf-8" } else { swap.content_type.as_str() })
            .body(())
            .map_err(|e| io::Error::other(e.to_string()))?;
        let mut out = respond.send_response(response, false).map_err(|e| io::Error::other(e.to_string()))?;
        out.send_data(Bytes::from(swap.body.clone()), true).map_err(|e| io::Error::other(e.to_string()))?;
        let (response_body, response_truncated) = clip(swap.body.as_bytes());
        note.record(Flow {
            id: 0,
            method,
            host: host.to_string(),
            path: original_path,
            status: swap.status,
            changed: true,
            request_headers,
            response_headers: format!(
                "content-type: {}",
                if swap.content_type.is_empty() { "text/plain; charset=utf-8" } else { swap.content_type.as_str() }
            ),
            request_body,
            response_body,
            request_truncated,
            response_truncated,
            content_type: swap.content_type.clone(),
        });
        return Ok(());
    }
    let (response_body, response_truncated, response_headers) = if !modify {
        let response = if response_headers_changed {
            let mut builder = http::Response::builder().status(status);
            for (name, value) in &resp_headers {
                if hop(name) || name.eq_ignore_ascii_case("content-length") {
                    continue;
                }
                builder = builder.header(name, value);
            }
            builder.body(()).map_err(|e| io::Error::other(e.to_string()))?
        } else {
            http::Response::from_parts(resp_parts, ())
        };
        let mut out = respond.send_response(response, false).map_err(|e| io::Error::other(e.to_string()))?;
        let (kept, truncated) = pipe_h2(&mut resp_body, &mut out).await?;
        (kept, truncated, format_headers(&resp_headers))
    } else {
        let resp_data = read_h2_body(&mut resp_body, true).await?;
        let (resp_data, body_changed) = rewrite(&list, "response", host, &path, &resp_headers, resp_data);
        changed |= body_changed;
        let mut builder = http::Response::builder().status(status);
        for (name, value) in &resp_headers {
            if hop(name) || name.eq_ignore_ascii_case("content-length") || (body_changed && name.eq_ignore_ascii_case("content-encoding")) {
                continue;
            }
            builder = builder.header(name, value);
        }
        let response = builder.body(()).map_err(|e| io::Error::other(e.to_string()))?;
        let mut out = respond.send_response(response, false).map_err(|e| io::Error::other(e.to_string()))?;
        let (kept, truncated) = clip(&resp_data);
        out.send_data(Bytes::from(resp_data), true).map_err(|e| io::Error::other(e.to_string()))?;
        (kept, truncated, format_headers(&resp_headers))
    };
    note.record(Flow {
        id: 0,
        method,
        host: host.to_string(),
        path: original_path,
        status: status.as_u16(),
        changed: changed || response_headers_changed,
        request_headers,
        response_headers: response_headers.clone(),
        request_body,
        response_body,
        request_truncated,
        response_truncated,
        content_type: super::content_type_of(&response_headers),
    });
    Ok(())
}

async fn pipe_h2(body: &mut h2::RecvStream, out: &mut h2::SendStream<Bytes>) -> io::Result<(Vec<u8>, bool)> {
    let mut kept = Vec::new();
    let mut truncated = false;
    while let Some(frame) = body.data().await {
        let frame = frame.map_err(|e| io::Error::other(e.to_string()))?;
        let n = frame.len();
        if kept.len() < super::FLOW_BODY {
            let room = super::FLOW_BODY - kept.len();
            if n > room {
                truncated = true;
                kept.extend_from_slice(&frame[..room]);
            } else {
                kept.extend_from_slice(&frame);
            }
        } else if n > 0 {
            truncated = true;
        }
        out.send_data(frame, false).map_err(|e| io::Error::other(e.to_string()))?;
        let _ = body.flow_control().release_capacity(n);
    }
    out.send_data(Bytes::new(), true).map_err(|e| io::Error::other(e.to_string()))?;
    Ok((kept, truncated))
}

async fn drain_h2(body: &mut h2::RecvStream) -> io::Result<()> {
    while let Some(frame) = body.data().await {
        let frame = frame.map_err(|e| io::Error::other(e.to_string()))?;
        let n = frame.len();
        let _ = body.flow_control().release_capacity(n);
    }
    Ok(())
}

fn header_list(headers: &http::HeaderMap) -> Vec<(String, String)> {
    headers.iter().filter_map(|(name, value)| Some((name.as_str().to_string(), value.to_str().ok()?.to_string()))).collect()
}

async fn read_h2_body(body: &mut h2::RecvStream, keep: bool) -> io::Result<Vec<u8>> {
    let mut data = Vec::new();
    while let Some(frame) = body.data().await {
        let frame = frame.map_err(|e| io::Error::other(e.to_string()))?;
        let n = frame.len();
        if keep && data.len().saturating_add(n) > MAX_BODY {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "body is over 8 MiB"));
        }
        if keep || data.len().saturating_add(n) <= MAX_BODY {
            data.extend_from_slice(&frame);
        }
        let _ = body.flow_control().release_capacity(n);
    }
    Ok(data)
}
