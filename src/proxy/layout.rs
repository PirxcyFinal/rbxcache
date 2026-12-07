//! Where the Windows player's OpenSSL 3.5 keeps a connection's secrets.
//!
//! A candidate is accepted only when its traffic and finished secrets rederive from the
//! handshake and master secrets. A random run of bytes that happens to contain the client
//! random does not pass. TLS 1.2 is accepted on the shape of the session it points at; a
//! record that authenticates is what later proves the master secret.

use subtle::ConstantTimeEq;

use super::tls::expand_label;

const STRUCT: usize = 0x900;
const METHOD: usize = 0x18;
const VERSION: usize = 0x48;
const TLS12: u32 = 0x303;
const TLS13: u32 = 0x304;
const CLIENT_RANDOM: usize = 0x184;
const SERVER_RANDOM: usize = 0x164;
const FLAGS: usize = 0x78;
const HANDSHAKE: usize = 0x5b4;
const MASTER: usize = 0x5f4;
const CLIENT_FINISHED: usize = 0x674;
const SERVER_FINISHED: usize = 0x6b4;
const FINISHED_HASH: usize = 0x6f4;
const HANDSHAKE_HASH: usize = 0x734;
const CLIENT_TRAFFIC: usize = 0x774;
const SERVER_TRAFFIC: usize = 0x7b4;
const EXPORTER: usize = 0x7f4;
const SESSIONS: [usize; 2] = [0x8f8, 0x900];
const SESSION_READ: usize = 80 + 48;

/// Secrets for one connection, keyed later by its client random.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Secrets {
    Tls13 { client_handshake: Vec<u8>, server_handshake: Vec<u8>, client_traffic: Vec<u8>, server_traffic: Vec<u8> },
    Tls12 { master: Vec<u8> },
}

fn u32_at(raw: &[u8], at: usize) -> Option<u32> {
    let b = raw.get(at..at + 4)?;
    Some(u32::from_le_bytes([b[0], b[1], b[2], b[3]]))
}

fn u64_at(raw: &[u8], at: usize) -> Option<u64> {
    let b: [u8; 8] = raw.get(at..at + 8)?.try_into().ok()?;
    Some(u64::from_le_bytes(b))
}

fn credible(bytes: &[u8]) -> bool {
    let mut seen = [false; 256];
    for &b in bytes {
        seen[b as usize] = true;
    }
    seen.iter().filter(|p| **p).count() >= 20
}

/// `read` copies memory from the player. `module` is the executable's address range; the
/// connection's method pointer has to land inside it.
pub fn validate(raw: &[u8], read: &dyn Fn(u64, &mut [u8]) -> bool, module: std::ops::Range<u64>) -> Option<Secrets> {
    if raw.len() < STRUCT {
        return None;
    }
    let method = u64_at(raw, METHOD)?;
    if !module.contains(&method) {
        return None;
    }
    let version = u32_at(raw, VERSION)?;
    if version == TLS13 {
        return tls13(raw);
    }
    if version == TLS12 {
        return tls12(raw, read);
    }
    None
}

fn tls13(raw: &[u8]) -> Option<Secrets> {
    if u32_at(raw, FLAGS)? != 0 {
        return None;
    }
    let client = raw.get(CLIENT_RANDOM..CLIENT_RANDOM + 32)?;
    let server = raw.get(SERVER_RANDOM..SERVER_RANDOM + 32)?;
    if !credible(client) || !credible(server) {
        return None;
    }
    let finished = raw.get(FINISHED_HASH..FINISHED_HASH + 64)?;
    let handshake = raw.get(HANDSHAKE_HASH..HANDSHAKE_HASH + 64)?;
    let size = [32, 48].into_iter().find(|&n| {
        credible(&finished[..n]) && credible(&handshake[..n]) && finished[n..].iter().all(|&b| b == 0) && handshake[n..].iter().all(|&b| b == 0)
    })?;
    let sha384 = size == 48;
    let field = |at: usize| raw.get(at..at + size);
    let derive = |secret: &[u8], label: &[u8], context: &[u8]| expand_label(secret, label, size, sha384, context);
    let hs = field(HANDSHAKE)?;
    let master = field(MASTER)?;
    let client_hs = derive(hs, b"c hs traffic", &handshake[..size]);
    let server_hs = derive(hs, b"s hs traffic", &handshake[..size]);
    let client_traffic = field(CLIENT_TRAFFIC)?;
    let server_traffic = field(SERVER_TRAFFIC)?;
    let checks = [
        (client_traffic, derive(master, b"c ap traffic", &finished[..size])),
        (server_traffic, derive(master, b"s ap traffic", &finished[..size])),
        (field(CLIENT_FINISHED)?, derive(&client_hs, b"finished", b"")),
        (field(SERVER_FINISHED)?, derive(&server_hs, b"finished", b"")),
        (field(EXPORTER)?, derive(master, b"exp master", &finished[..size])),
    ];
    if checks.iter().any(|(stored, derived)| !bool::from(stored.ct_eq(derived))) {
        return None;
    }
    Some(Secrets::Tls13 {
        client_handshake: client_hs,
        server_handshake: server_hs,
        client_traffic: client_traffic.to_vec(),
        server_traffic: server_traffic.to_vec(),
    })
}

fn tls12(raw: &[u8], read: &dyn Fn(u64, &mut [u8]) -> bool) -> Option<Secrets> {
    if u32_at(raw, FLAGS)? != 0 {
        return None;
    }
    let client = raw.get(CLIENT_RANDOM..CLIENT_RANDOM + 32)?;
    let server = raw.get(SERVER_RANDOM..SERVER_RANDOM + 32)?;
    if !credible(client) || !credible(server) {
        return None;
    }
    for at in SESSIONS {
        let pointer = u64_at(raw, at)?;
        if !(0x10000..0x0000_8000_0000_0000).contains(&pointer) || pointer & 7 != 0 {
            continue;
        }
        let mut session = [0; SESSION_READ];
        if !read(pointer, &mut session) {
            continue;
        }
        if u32_at(&session, 0) != Some(TLS12) || u64_at(&session, 8) != Some(48) {
            continue;
        }
        let master = &session[80..];
        if credible(master) {
            return Some(Secrets::Tls12 { master: master.to_vec() });
        }
    }
    None
}

/// How far the client random sits into the connection. A scan that finds the random
/// subtracts this to reach the start.
pub const CLIENT_RANDOM_OFFSET: u64 = CLIENT_RANDOM as u64;

pub const STRUCT_SIZE: usize = STRUCT;

#[cfg(test)]
mod tests {
    use super::*;

    fn derive(secret: &[u8], label: &[u8], context: &[u8]) -> Vec<u8> {
        super::super::tls::expand_label(secret, label, 32, false, context)
    }

    #[test]
    fn a_connection_that_rederives_is_kept() {
        let mut raw = vec![0u8; STRUCT.max(SESSIONS[1] + 8)];
        raw[METHOD..METHOD + 8].copy_from_slice(&0x1500u64.to_le_bytes());
        raw[VERSION..VERSION + 4].copy_from_slice(&TLS13.to_le_bytes());
        for (i, b) in raw[CLIENT_RANDOM..CLIENT_RANDOM + 32].iter_mut().enumerate() {
            *b = i as u8;
        }
        for (i, b) in raw[SERVER_RANDOM..SERVER_RANDOM + 32].iter_mut().enumerate() {
            *b = 255 - i as u8;
        }
        let hs_secret = [3u8; 32];
        let master = [4u8; 32];
        let hs_hash: Vec<u8> = (0..32).collect();
        let fin_hash: Vec<u8> = (32..64).collect();
        raw[HANDSHAKE..HANDSHAKE + 32].copy_from_slice(&hs_secret);
        raw[MASTER..MASTER + 32].copy_from_slice(&master);
        raw[HANDSHAKE_HASH..HANDSHAKE_HASH + 32].copy_from_slice(&hs_hash);
        raw[FINISHED_HASH..FINISHED_HASH + 32].copy_from_slice(&fin_hash);
        let client_hs = derive(&hs_secret, b"c hs traffic", &hs_hash);
        let server_hs = derive(&hs_secret, b"s hs traffic", &hs_hash);
        raw[CLIENT_TRAFFIC..CLIENT_TRAFFIC + 32].copy_from_slice(&derive(&master, b"c ap traffic", &fin_hash));
        raw[SERVER_TRAFFIC..SERVER_TRAFFIC + 32].copy_from_slice(&derive(&master, b"s ap traffic", &fin_hash));
        raw[CLIENT_FINISHED..CLIENT_FINISHED + 32].copy_from_slice(&derive(&client_hs, b"finished", b""));
        raw[SERVER_FINISHED..SERVER_FINISHED + 32].copy_from_slice(&derive(&server_hs, b"finished", b""));
        raw[EXPORTER..EXPORTER + 32].copy_from_slice(&derive(&master, b"exp master", &fin_hash));
        let found = validate(&raw, &|_, _| false, 0x1000..0x2000).unwrap();
        match found {
            Secrets::Tls13 { client_traffic, .. } => assert_eq!(client_traffic, derive(&master, b"c ap traffic", &fin_hash)),
            Secrets::Tls12 { .. } => panic!("tls 1.3 connection read as 1.2"),
        }
    }

    #[test]
    fn a_flipped_secret_is_refused() {
        let mut raw = vec![0u8; STRUCT];
        raw[METHOD..METHOD + 8].copy_from_slice(&0x1500u64.to_le_bytes());
        raw[VERSION..VERSION + 4].copy_from_slice(&TLS13.to_le_bytes());
        for i in 0..32 {
            raw[CLIENT_RANDOM + i] = i as u8;
            raw[SERVER_RANDOM + i] = 255 - i as u8;
        }
        assert!(validate(&raw, &|_, _| false, 0x1000..0x2000).is_none());
    }
}
