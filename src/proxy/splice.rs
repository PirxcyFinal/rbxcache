//! One Roblox TLS connection, relayed to the real server and decrypted with the player's keys.
//!
//! The handshake bytes are copied through unchanged. Once the traffic secrets show up in the
//! player, application records are decrypted and handed to the HTTP layer, and what HTTP writes
//! back is encrypted as new records. If the secrets never show up, the rest of the connection
//! is copied encrypted, so a miss does not kick the game.

use std::net::Ipv4Addr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;

use bytes::Bytes;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::sync::mpsc;

use super::http::{self, End};
use super::layout::Secrets;
use super::tls::{self, Cipher, Handshakes, Traffic, Traffic12};
use super::{Gate, Note};

const RECORD_MAX: usize = tls::MAX_PLAINTEXT + 256;

pub async fn accept(stream: TcpStream, hosts: Arc<std::collections::HashMap<String, Ipv4Addr>>, live: Gate, note: Arc<Note>, stop: Arc<AtomicBool>) {
    stream.set_nodelay(true).ok();
    if let Err(e) = connection(stream, hosts, live, note.clone(), stop).await {
        note.push(e);
    }
}

async fn connection(
    client: TcpStream,
    hosts: Arc<std::collections::HashMap<String, Ipv4Addr>>,
    live: Gate,
    note: Arc<Note>,
    stop: Arc<AtomicBool>,
) -> Result<(), String> {
    let (mut client_r, mut client_w) = client.into_split();
    let (host, random, hello) = read_hello(&mut client_r).await.map_err(|e| e.to_string())?;
    let Some(ip) = hosts.get(&host).copied() else {
        return Ok(());
    };
    let upstream = tokio::time::timeout(Duration::from_secs(10), TcpStream::connect((ip, 443)))
        .await
        .map_err(|_| format!("{host}: the real server did not answer"))?
        .map_err(|e| format!("{host}: {e}"))?;
    upstream.set_nodelay(true).ok();
    let (mut upstream_r, mut upstream_w) = upstream.into_split();
    for record in &hello {
        upstream_w.write_all(record).await.map_err(|e| e.to_string())?;
    }

    let (client_tx, client_rx) = mpsc::channel(32);
    let (server_tx, server_rx) = mpsc::channel(32);
    let (to_server_tx, mut to_server_rx) = mpsc::unbounded_channel();
    let (to_client_tx, mut to_client_rx) = mpsc::unbounded_channel();
    let (rec_c_tx, mut rec_c_rx) = mpsc::channel(64);
    let (rec_s_tx, mut rec_s_rx) = mpsc::channel(64);
    tokio::spawn(async move {
        while let Ok(record) = read_record(&mut client_r).await {
            if rec_c_tx.send(record).await.is_err() {
                break;
            }
        }
    });
    tokio::spawn(async move {
        while let Ok(record) = read_record(&mut upstream_r).await {
            if rec_s_tx.send(record).await.is_err() {
                break;
            }
        }
    });

    let http = tokio::spawn(http::run(End::new(client_rx, to_client_tx), End::new(server_rx, to_server_tx), host.clone(), live, note.clone()));
    let mut side = [Side::default(), Side::default()];
    let mut cipher_id = None;
    let mut server_random = Vec::new();
    let mut client_finished = false;
    let mut passthrough = false;
    let mut saw_plain = false;

    loop {
        if stop.load(Ordering::Relaxed) {
            break;
        }
        tokio::select! {
            biased;
            Some(plain) = to_server_rx.recv(), if side[0].output.is_some() => {
                if !write_plain(&mut side[0].output, &mut upstream_w, &plain).await { break; }
            }
            Some(plain) = to_client_rx.recv(), if side[1].output.is_some() => {
                if !write_plain(&mut side[1].output, &mut client_w, &plain).await { break; }
            }
            Some(record) = rec_c_rx.recv() => {
                if !on_record(true, record, &mut side, &random, &mut server_random, &mut cipher_id, &mut client_finished, &mut passthrough, &mut saw_plain, &client_tx, &mut upstream_w, &stop).await { break; }
            }
            Some(record) = rec_s_rx.recv() => {
                if !on_record(false, record, &mut side, &random, &mut server_random, &mut cipher_id, &mut client_finished, &mut passthrough, &mut saw_plain, &server_tx, &mut client_w, &stop).await { break; }
            }
            else => break,
        }
    }
    http.abort();
    Ok(())
}

struct Side {
    hello: Handshakes,
    post: Handshakes,
    input: Option<Cipher>,
    output: Option<Cipher>,
    handshake: Option<Cipher>,
    handshake_n: u64,
    ccs: bool,
}

impl Default for Side {
    fn default() -> Self {
        Self { hello: Handshakes::new(), post: Handshakes::new(), input: None, output: None, handshake: None, handshake_n: 0, ccs: false }
    }
}

#[allow(clippy::too_many_arguments)]
async fn on_record(
    from_client: bool,
    record: Vec<u8>,
    side: &mut [Side; 2],
    random: &[u8; 32],
    server_random: &mut Vec<u8>,
    cipher_id: &mut Option<u16>,
    client_finished: &mut bool,
    passthrough: &mut bool,
    saw_plain: &mut bool,
    plain_tx: &mpsc::Sender<Bytes>,
    wire: &mut tokio::net::tcp::OwnedWriteHalf,
    stop: &Arc<AtomicBool>,
) -> bool {
    let index = if from_client { 0 } else { 1 };
    if *passthrough {
        return wire.write_all(&record).await.is_ok();
    }
    let id = *cipher_id;
    if id.is_some_and(tls::is_tls12) {
        return tls12_record(from_client, record, side, random, server_random, cipher_id, passthrough, saw_plain, plain_tx, wire, stop).await;
    }
    if record[0] != 23 {
        if record[0] == 22 {
            note_hello(from_client, &record, side, server_random, cipher_id);
        }
        return wire.write_all(&record).await.is_ok();
    }
    if !*client_finished {
        side[index].handshake_n += 1;
        if from_client {
            *client_finished = true;
        }
        return wire.write_all(&record).await.is_ok();
    }
    if !install_tls13(side, random, cipher_id, stop).await {
        if !*saw_plain {
            *passthrough = true;
            return wire.write_all(&record).await.is_ok();
        }
        return false;
    }
    let kind_and_body = side[index].input.as_mut().and_then(|c| c.decrypt(&record));
    let Some((kind, body)) = kind_and_body else {
        if let Some(hs) = side[index].handshake.as_mut() {
            if hs.decrypt(&record).is_some() {
                return wire.write_all(&record).await.is_ok();
            }
        }
        return !*saw_plain && {
            *passthrough = true;
            wire.write_all(&record).await.is_ok()
        };
    };
    if from_client {
        let _ = install_tls13(side, random, cipher_id, stop).await;
        *saw_plain = true;
    }
    match kind {
        23 => plain_tx.send(Bytes::from(body)).await.is_ok(),
        21 => false,
        _ => {
            if let Some(out) = side[index].output.as_mut().and_then(|c| c.encrypt(&body, 22)) {
                let _ = wire.write_all(&out).await;
            }
            for (msg, data) in side[index].post.feed(&body) {
                if msg == 24 && (data == [0] || data == [1]) {
                    if let Some(c) = side[index].input.as_mut() {
                        c.update();
                    }
                    if let Some(c) = side[index].output.as_mut() {
                        c.update();
                    }
                }
            }
            true
        }
    }
}

fn note_hello(from_client: bool, record: &[u8], side: &mut [Side; 2], server_random: &mut Vec<u8>, cipher_id: &mut Option<u16>) {
    let index = if from_client { 0 } else { 1 };
    for (kind, body) in side[index].hello.feed(&record[5..]) {
        if kind == 2 && !from_client {
            if let Some((random, cipher)) = tls::server_hello(&body) {
                *server_random = random;
                *cipher_id = Some(cipher);
            }
        }
    }
}

async fn install_tls13(side: &mut [Side; 2], random: &[u8; 32], cipher_id: &Option<u16>, stop: &Arc<AtomicBool>) -> bool {
    if side[0].input.is_some() && side[1].input.is_some() {
        return true;
    }
    let Some(id) = cipher_id.filter(|id| tls::is_tls13(*id)) else { return false };
    let Some(Secrets::Tls13 { client_handshake, server_handshake, client_traffic, server_traffic }) = wait_secrets(random, stop).await else {
        return false;
    };
    let pairs = [(0, client_traffic, client_handshake), (1, server_traffic, server_handshake)];
    for (index, traffic, handshake) in pairs {
        let input = Traffic::new(&traffic, id).map(Cipher::V13);
        let output = Traffic::new(&traffic, id).map(Cipher::V13);
        let mut hs = Traffic::new(&handshake, id).map(Cipher::V13);
        // Handshake records already relayed used this many sequence numbers. Traffic keys
        // start at zero: those records were not protected with them.
        if let Some(Cipher::V13(c)) = hs.as_mut() {
            c.sequence = side[index].handshake_n;
        }
        side[index].input = input;
        side[index].output = output;
        side[index].handshake = hs;
    }
    true
}

#[allow(clippy::too_many_arguments)]
async fn tls12_record(
    from_client: bool,
    record: Vec<u8>,
    side: &mut [Side; 2],
    random: &[u8; 32],
    server_random: &mut Vec<u8>,
    cipher_id: &mut Option<u16>,
    passthrough: &mut bool,
    saw_plain: &mut bool,
    plain_tx: &mpsc::Sender<Bytes>,
    wire: &mut tokio::net::tcp::OwnedWriteHalf,
    stop: &Arc<AtomicBool>,
) -> bool {
    let index = if from_client { 0 } else { 1 };
    let kind = record[0];
    if kind == 20 && !side[index].ccs {
        side[index].ccs = true;
        return wire.write_all(&record).await.is_ok();
    }
    if !side[index].ccs {
        if kind == 22 {
            note_hello(from_client, &record, side, server_random, cipher_id);
        }
        return wire.write_all(&record).await.is_ok();
    }
    if kind == 22 && side[index].input.is_none() {
        side[index].handshake_n += 1;
        return wire.write_all(&record).await.is_ok();
    }
    if !install_tls12(side, random, server_random, cipher_id, stop).await {
        if !*saw_plain {
            *passthrough = true;
            return wire.write_all(&record).await.is_ok();
        }
        return false;
    }
    match side[index].input.as_mut().and_then(|c| c.decrypt(&record)) {
        Some((23, body)) => {
            *saw_plain = true;
            plain_tx.send(Bytes::from(body)).await.is_ok()
        }
        Some((21, _)) => false,
        Some((kind, body)) => {
            if let Some(out) = side[index].output.as_mut().and_then(|c| c.encrypt(&body, kind)) {
                wire.write_all(&out).await.is_ok()
            } else {
                false
            }
        }
        None => {
            if !*saw_plain {
                *passthrough = true;
                wire.write_all(&record).await.is_ok()
            } else {
                false
            }
        }
    }
}

async fn install_tls12(side: &mut [Side; 2], random: &[u8; 32], server_random: &[u8], cipher_id: &Option<u16>, stop: &Arc<AtomicBool>) -> bool {
    if side[0].input.is_some() {
        return true;
    }
    let Some(id) = cipher_id.filter(|id| tls::is_tls12(*id)) else { return false };
    if server_random.len() != 32 {
        return false;
    }
    let Some(Secrets::Tls12 { master }) = wait_secrets(random, stop).await else { return false };
    let Some((ck, sk, ci, si)) = Traffic12::keys(&master, id, random, server_random) else { return false };
    let Some(client_in) = Traffic12::new(&ck, &ci, id, side[0].handshake_n) else { return false };
    let Some(client_out) = Traffic12::new(&ck, &ci, id, side[0].handshake_n) else { return false };
    let Some(server_in) = Traffic12::new(&sk, &si, id, side[1].handshake_n) else { return false };
    let Some(server_out) = Traffic12::new(&sk, &si, id, side[1].handshake_n) else { return false };
    side[0].input = Some(Cipher::V12(client_in));
    side[0].output = Some(Cipher::V12(client_out));
    side[1].input = Some(Cipher::V12(server_in));
    side[1].output = Some(Cipher::V12(server_out));
    true
}

async fn wait_secrets(random: &[u8; 32], stop: &Arc<AtomicBool>) -> Option<Secrets> {
    let random = *random;
    let stop = stop.clone();
    let scan = tokio::spawn(async move {
        let deadline = tokio::time::Instant::now() + Duration::from_secs(8);
        loop {
            if stop.load(Ordering::Relaxed) || tokio::time::Instant::now() > deadline {
                return None;
            }
            let random = random;
            let stop = stop.clone();
            if let Some(found) = tokio::task::spawn_blocking(move || super::scan::lookup(&random, &stop)).await.ok().flatten() {
                return Some(found);
            }
            tokio::time::sleep(Duration::from_millis(200)).await;
        }
    });
    let abort = scan.abort_handle();
    let found = tokio::time::timeout(Duration::from_secs(10), scan).await.ok().and_then(|r| r.ok()).flatten();
    abort.abort();
    found
}

async fn write_plain(cipher: &mut Option<Cipher>, wire: &mut tokio::net::tcp::OwnedWriteHalf, plain: &Bytes) -> bool {
    let Some(cipher) = cipher.as_mut() else { return false };
    let mut offset = 0;
    while offset < plain.len() {
        let end = (offset + tls::MAX_PLAINTEXT).min(plain.len());
        let Some(record) = cipher.encrypt(&plain[offset..end], 23) else { return false };
        if wire.write_all(&record).await.is_err() {
            return false;
        }
        offset = end;
    }
    if plain.is_empty() {
        return true;
    }
    true
}

async fn read_record<R: tokio::io::AsyncRead + Unpin>(r: &mut R) -> std::io::Result<Vec<u8>> {
    let mut head = [0u8; 5];
    r.read_exact(&mut head).await?;
    let len = u16::from_be_bytes([head[3], head[4]]) as usize;
    if len > RECORD_MAX {
        return Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "tls record"));
    }
    let mut record = vec![0; 5 + len];
    record[..5].copy_from_slice(&head);
    r.read_exact(&mut record[5..]).await?;
    Ok(record)
}

async fn read_hello<R: tokio::io::AsyncRead + Unpin>(r: &mut R) -> std::io::Result<(String, [u8; 32], Vec<Vec<u8>>)> {
    let mut hands = Handshakes::new();
    let mut records = Vec::new();
    for _ in 0..8 {
        let record = read_record(r).await?;
        if record[0] != 22 {
            return Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "expected a client hello"));
        }
        let body = record[5..].to_vec();
        records.push(record);
        for (kind, message) in hands.feed(&body) {
            if kind == 1 {
                let Some((random, host)) = tls::client_hello(&message) else {
                    return Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "client hello had no server name"));
                };
                return Ok((host, random, records));
            }
        }
    }
    Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "no client hello"))
}
