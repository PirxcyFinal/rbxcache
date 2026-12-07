//! TLS record protection for a connection whose traffic secrets are already known.
//!
//! Nothing here does a handshake. The splice relays the handshake the client and the server
//! already agreed, then uses these ciphers on the application records. TLS 1.3 hides the content
//! type inside the ciphertext. TLS 1.2 AES-GCM puts an 8-byte nonce in front of it.

use aes_gcm::aead::{Aead, KeyInit, Payload};
use aes_gcm::{Aes128Gcm, Aes256Gcm};
use chacha20poly1305::ChaCha20Poly1305;
use hmac::{Hmac, Mac};
use sha2::{Sha256, Sha384};

pub const MAX_PLAINTEXT: usize = 1 << 14;
const TAG: usize = 16;
const HEADER: usize = 5;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Hash {
    Sha256,
    Sha384,
}

impl Hash {
    fn hmac(self, key: &[u8], parts: &[&[u8]]) -> Vec<u8> {
        fn digest<M: Mac + KeyInit>(key: &[u8], parts: &[&[u8]]) -> Vec<u8> {
            let mut mac = <M as KeyInit>::new_from_slice(key).expect("HMAC takes a key of any length");
            for part in parts {
                mac.update(part);
            }
            mac.finalize().into_bytes().to_vec()
        }
        match self {
            Self::Sha256 => digest::<Hmac<Sha256>>(key, parts),
            Self::Sha384 => digest::<Hmac<Sha384>>(key, parts),
        }
    }
}

/// HKDF-Expand-Label from RFC 8446. `label` is without the `tls13 ` prefix.
pub fn expand_label(secret: &[u8], label: &[u8], length: usize, sha384: bool, context: &[u8]) -> Vec<u8> {
    let hash = if sha384 { Hash::Sha384 } else { Hash::Sha256 };
    let full = [b"tls13 ".as_slice(), label].concat();
    let mut info = Vec::new();
    info.extend_from_slice(&(length as u16).to_be_bytes());
    info.push(full.len() as u8);
    info.extend_from_slice(&full);
    info.push(context.len() as u8);
    info.extend_from_slice(context);
    let mut out = Vec::new();
    let mut block = Vec::new();
    let mut counter = 1u8;
    while out.len() < length {
        block = hash.hmac(secret, &[&block, &info, &[counter]]);
        out.extend_from_slice(&block);
        counter = counter.wrapping_add(1);
    }
    out.truncate(length);
    out
}

fn prf(hash: Hash, secret: &[u8], label: &[u8], seed: &[u8], length: usize) -> Vec<u8> {
    let data = [label, seed].concat();
    let mut a = data.clone();
    let mut out = Vec::new();
    while out.len() < length {
        a = hash.hmac(secret, &[&a]);
        out.extend(hash.hmac(secret, &[&a, &data]));
    }
    out.truncate(length);
    out
}

enum Seal {
    Aes128(Box<Aes128Gcm>),
    Aes256(Box<Aes256Gcm>),
    ChaCha(Box<ChaCha20Poly1305>),
}

impl Seal {
    fn new(kind: u8, key: &[u8]) -> Option<Self> {
        Some(match kind {
            0 => Self::Aes128(Box::new(Aes128Gcm::new_from_slice(key).ok()?)),
            1 => Self::Aes256(Box::new(Aes256Gcm::new_from_slice(key).ok()?)),
            _ => Self::ChaCha(Box::new(ChaCha20Poly1305::new_from_slice(key).ok()?)),
        })
    }

    fn seal(&self, nonce: &[u8; 12], aad: &[u8], msg: &[u8]) -> Option<Vec<u8>> {
        let payload = Payload { msg, aad };
        match self {
            Self::Aes128(a) => a.encrypt(aes_gcm::Nonce::from_slice(nonce), payload).ok(),
            Self::Aes256(a) => a.encrypt(aes_gcm::Nonce::from_slice(nonce), payload).ok(),
            Self::ChaCha(a) => a.encrypt(chacha20poly1305::Nonce::from_slice(nonce), payload).ok(),
        }
    }

    fn open(&self, nonce: &[u8; 12], aad: &[u8], msg: &[u8]) -> Option<Vec<u8>> {
        let payload = Payload { msg, aad };
        match self {
            Self::Aes128(a) => a.decrypt(aes_gcm::Nonce::from_slice(nonce), payload).ok(),
            Self::Aes256(a) => a.decrypt(aes_gcm::Nonce::from_slice(nonce), payload).ok(),
            Self::ChaCha(a) => a.decrypt(chacha20poly1305::Nonce::from_slice(nonce), payload).ok(),
        }
    }
}

fn suite(id: u16) -> Option<(u8, bool, usize)> {
    // kind, sha384, key length. TLS 1.3 suites, then TLS 1.2 AES-GCM suites.
    Some(match id {
        0x1301 => (0, false, 16),
        0x1302 => (1, true, 32),
        0x1303 => (2, false, 32),
        0x009c | 0x009e | 0xc02b | 0xc02f => (0, false, 16),
        0x009d | 0x009f | 0xc02c | 0xc030 => (1, true, 32),
        _ => return None,
    })
}

pub fn is_tls13(id: u16) -> bool {
    matches!(id, 0x1301..=0x1303)
}

pub fn is_tls12(id: u16) -> bool {
    suite(id).is_some() && !is_tls13(id)
}

fn header(kind: u8, len: usize) -> [u8; 5] {
    let n = len as u16;
    [kind, 3, 3, (n >> 8) as u8, n as u8]
}

/// One direction of TLS 1.3, from its traffic secret.
pub struct Traffic {
    secret: Vec<u8>,
    sha384: bool,
    aead: Seal,
    iv: [u8; 12],
    pub sequence: u64,
}

impl Traffic {
    pub fn new(secret: &[u8], cipher: u16) -> Option<Self> {
        let (kind, sha384, key_len) = suite(cipher).filter(|_| is_tls13(cipher))?;
        let key = expand_label(secret, b"key", key_len, sha384, b"");
        let iv = expand_label(secret, b"iv", 12, sha384, b"");
        Some(Self { secret: secret.to_vec(), sha384, aead: Seal::new(kind, &key)?, iv: iv.try_into().ok()?, sequence: 0 })
    }

    fn nonce(&self) -> [u8; 12] {
        let mut nonce = self.iv;
        let seq = self.sequence.to_be_bytes();
        for (i, byte) in seq.iter().enumerate() {
            nonce[4 + i] ^= byte;
        }
        nonce
    }

    pub fn decrypt(&mut self, record: &[u8]) -> Option<(u8, Vec<u8>)> {
        if record.len() < HEADER + TAG {
            return None;
        }
        let (head, cipher) = record.split_at(HEADER);
        let plain = self.aead.open(&self.nonce(), head, cipher)?;
        self.sequence = self.sequence.wrapping_add(1);
        let end = plain.iter().rposition(|&b| b != 0)?;
        let kind = plain[end];
        if !matches!(kind, 21..=23) {
            return None;
        }
        Some((kind, plain[..end].to_vec()))
    }

    pub fn encrypt(&mut self, content: &[u8], kind: u8) -> Option<Vec<u8>> {
        if content.len() + 1 > MAX_PLAINTEXT {
            return None;
        }
        let mut inner = content.to_vec();
        inner.push(kind);
        let head = header(23, inner.len() + TAG);
        let sealed = self.aead.seal(&self.nonce(), &head, &inner)?;
        self.sequence = self.sequence.wrapping_add(1);
        let mut record = head.to_vec();
        record.extend(sealed);
        Some(record)
    }

    /// The next traffic secret, after a KeyUpdate.
    pub fn update(&mut self) -> Option<()> {
        let secret = expand_label(&self.secret, b"traffic upd", self.secret.len(), self.sha384, b"");
        let next = Self::new(
            &secret,
            if self.sha384 {
                0x1302
            } else if matches!(self.aead, Seal::ChaCha(_)) {
                0x1303
            } else {
                0x1301
            },
        )?;
        *self = next;
        Some(())
    }
}

/// One direction of TLS 1.2 AES-GCM. Outgoing records use their own explicit nonces, so a
/// changed body never repeats a nonce the peer already used.
pub struct Traffic12 {
    aead: Seal,
    iv: [u8; 4],
    pub sequence: u64,
    explicit: u64,
}

impl Traffic12 {
    #[allow(clippy::type_complexity)]
    pub fn keys(master: &[u8], cipher: u16, client_random: &[u8], server_random: &[u8]) -> Option<(Vec<u8>, Vec<u8>, Vec<u8>, Vec<u8>)> {
        let (kind, sha384, key_len) = suite(cipher).filter(|_| is_tls12(cipher))?;
        if master.len() != 48 || client_random.len() != 32 || server_random.len() != 32 {
            return None;
        }
        let _ = kind;
        let hash = if sha384 { Hash::Sha384 } else { Hash::Sha256 };
        let seed = [server_random, client_random].concat();
        let block = prf(hash, master, b"key expansion", &seed, 2 * (key_len + 4));
        let (client_key, rest) = block.split_at(key_len);
        let (server_key, rest) = rest.split_at(key_len);
        let (client_iv, server_iv) = rest.split_at(4);
        Some((client_key.to_vec(), server_key.to_vec(), client_iv.to_vec(), server_iv.to_vec()))
    }

    pub fn new(key: &[u8], iv: &[u8], cipher: u16, sequence: u64) -> Option<Self> {
        let (kind, _, key_len) = suite(cipher).filter(|_| is_tls12(cipher))?;
        if key.len() != key_len || iv.len() != 4 {
            return None;
        }
        let mut fixed = [0; 4];
        fixed.copy_from_slice(iv);
        let explicit = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_nanos() as u64).unwrap_or(1);
        Some(Self { aead: Seal::new(kind, key)?, iv: fixed, sequence, explicit })
    }

    fn nonce(&self, explicit: &[u8]) -> [u8; 12] {
        let mut nonce = [0; 12];
        nonce[..4].copy_from_slice(&self.iv);
        nonce[4..].copy_from_slice(explicit);
        nonce
    }

    fn aad(&self, kind: u8, len: usize) -> Vec<u8> {
        let mut aad = self.sequence.to_be_bytes().to_vec();
        aad.push(kind);
        aad.extend_from_slice(&[3, 3]);
        aad.extend_from_slice(&(len as u16).to_be_bytes());
        aad
    }

    pub fn decrypt(&mut self, record: &[u8]) -> Option<(u8, Vec<u8>)> {
        if record.len() < HEADER + 8 + TAG || record[1..3] != [3, 3] {
            return None;
        }
        let len = u16::from_be_bytes([record[3], record[4]]) as usize;
        if len + HEADER != record.len() {
            return None;
        }
        let kind = record[0];
        let payload = &record[HEADER..];
        let (explicit, encrypted) = payload.split_at(8);
        let plain = self.aead.open(&self.nonce(explicit), &self.aad(kind, encrypted.len() - TAG), encrypted)?;
        self.sequence = self.sequence.wrapping_add(1);
        Some((kind, plain))
    }

    pub fn encrypt(&mut self, content: &[u8], kind: u8) -> Option<Vec<u8>> {
        if content.len() > MAX_PLAINTEXT {
            return None;
        }
        let explicit = self.explicit.to_be_bytes();
        self.explicit = self.explicit.wrapping_add(1);
        let sealed = self.aead.seal(&self.nonce(&explicit), &self.aad(kind, content.len()), content)?;
        let head = header(kind, 8 + sealed.len());
        self.sequence = self.sequence.wrapping_add(1);
        let mut record = head.to_vec();
        record.extend_from_slice(&explicit);
        record.extend(sealed);
        Some(record)
    }
}

/// A direction that may be TLS 1.2 or 1.3. The two versions frame records differently.
pub enum Cipher {
    V13(Traffic),
    V12(Traffic12),
}

impl Cipher {
    pub fn decrypt(&mut self, record: &[u8]) -> Option<(u8, Vec<u8>)> {
        match self {
            Self::V13(c) => c.decrypt(record),
            Self::V12(c) => c.decrypt(record),
        }
    }

    pub fn encrypt(&mut self, content: &[u8], kind: u8) -> Option<Vec<u8>> {
        match self {
            Self::V13(c) => c.encrypt(content, kind),
            Self::V12(c) => c.encrypt(content, kind),
        }
    }

    pub fn update(&mut self) {
        if let Self::V13(c) = self {
            let _ = c.update();
        }
    }
}

/// Handshake messages split across records. `feed` takes a handshake record's body.
pub struct Handshakes {
    buffer: Vec<u8>,
}

impl Handshakes {
    pub fn new() -> Self {
        Self { buffer: Vec::new() }
    }

    pub fn feed(&mut self, content: &[u8]) -> Vec<(u8, Vec<u8>)> {
        self.buffer.extend_from_slice(content);
        let mut out = Vec::new();
        let mut start = 0;
        while self.buffer.len() - start >= 4 {
            let size = (self.buffer[start + 1] as usize) << 16 | (self.buffer[start + 2] as usize) << 8 | self.buffer[start + 3] as usize;
            let end = start + 4 + size;
            if self.buffer.len() < end {
                break;
            }
            out.push((self.buffer[start], self.buffer[start + 4..end].to_vec()));
            start = end;
        }
        self.buffer.drain(..start);
        out
    }
}

fn u_at(bytes: &[u8], offset: usize, width: usize) -> usize {
    let end = (offset + width).min(bytes.len());
    bytes[offset.min(bytes.len())..end].iter().fold(0, |n, &b| n << 8 | b as usize)
}

/// The server name and client random from a ClientHello body.
pub fn client_hello(body: &[u8]) -> Option<([u8; 32], String)> {
    if body.len() < 35 {
        return None;
    }
    let mut random = [0; 32];
    random.copy_from_slice(&body[2..34]);
    let mut offset = 34;
    for width in [1, 2, 1] {
        let size = u_at(body, offset, width);
        offset = offset.saturating_add(width + size);
    }
    let ext_end = offset.saturating_add(2 + u_at(body, offset, 2)).min(body.len());
    offset = offset.saturating_add(2);
    while offset + 4 <= ext_end {
        let kind = u_at(body, offset, 2);
        let size = u_at(body, offset + 2, 2);
        let start = offset + 4;
        let value = body.get(start..start + size).unwrap_or(&[]);
        if kind == 0 && value.len() >= 5 && value[2] == 0 {
            let length = u_at(value, 3, 2);
            let name = value.get(5..5 + length)?;
            if !name.is_ascii() {
                return None;
            }
            let name = String::from_utf8_lossy(name).to_ascii_lowercase();
            return Some((random, name.trim_end_matches('.').to_string()));
        }
        offset = start + size;
    }
    None
}

/// The cipher suite from a ServerHello body.
pub fn server_hello(body: &[u8]) -> Option<(Vec<u8>, u16)> {
    if body.len() < 35 {
        return None;
    }
    let random = body[2..34].to_vec();
    let offset = 35 + body[34] as usize;
    let cipher = body.get(offset..offset + 2)?;
    Some((random, u16::from_be_bytes([cipher[0], cipher[1]])))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tls13_round_trip() {
        let secret = [7u8; 32];
        let mut writer = Traffic::new(&secret, 0x1301).unwrap();
        let mut reader = Traffic::new(&secret, 0x1301).unwrap();
        let record = writer.encrypt(b"hello", 23).unwrap();
        assert_eq!(reader.decrypt(&record).unwrap(), (23, b"hello".to_vec()));
    }

    #[test]
    fn client_hello_reads_the_server_name() {
        // version, random, empty session, one cipher, null compression, an SNI extension.
        let mut body = vec![3, 3];
        body.extend(std::iter::repeat_n(9, 32));
        body.extend([0, 0, 2, 0x13, 0x01, 1, 0]);
        let name = b"assetdelivery.roblox.com";
        let ext = {
            let mut data = vec![0, name.len() as u8 + 3, 0, 0, name.len() as u8];
            data.extend_from_slice(name);
            let mut v = vec![0, 0, (data.len() >> 8) as u8, data.len() as u8];
            v.extend(data);
            v
        };
        body.extend_from_slice(&(ext.len() as u16).to_be_bytes());
        body.extend(ext);
        let (random, host) = client_hello(&body).unwrap();
        assert_eq!(random, [9; 32]);
        assert_eq!(host, "assetdelivery.roblox.com");
    }
}
