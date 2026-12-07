//! Address lookup that does not use the hosts file.
//!
//! Once a host points at this PC, the system resolver would hand back 127.0.0.1 and the proxy
//! would connect to itself. These queries go to a public resolver instead.

use std::net::{Ipv4Addr, UdpSocket};
use std::time::Duration;

pub fn resolve(host: &str) -> Result<Ipv4Addr, String> {
    let mut last = format!("Could not look up {host}");
    for server in [Ipv4Addr::new(1, 1, 1, 1), Ipv4Addr::new(8, 8, 8, 8)] {
        match query(server, host) {
            Ok(ip) => return Ok(ip),
            Err(e) => last = e,
        }
    }
    Err(last)
}

fn query(server: Ipv4Addr, host: &str) -> Result<Ipv4Addr, String> {
    let id = (std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.subsec_nanos()).unwrap_or(1) & 0xffff) as u16;
    let packet = ask(id, host);
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).map_err(|e| e.to_string())?;
    socket.set_read_timeout(Some(Duration::from_secs(2))).ok();
    socket.send_to(&packet, (server, 53)).map_err(|e| e.to_string())?;
    let mut buf = [0u8; 512];
    let (n, _) = socket.recv_from(&mut buf).map_err(|e| format!("no answer for {host} ({e})"))?;
    parse(&buf[..n], host).ok_or_else(|| format!("no address for {host}"))
}

fn ask(id: u16, host: &str) -> Vec<u8> {
    let mut packet = vec![
        (id >> 8) as u8,
        id as u8,
        1,
        0, // recursion
        0,
        1, // one question
        0,
        0,
        0,
        0,
        0,
        0,
    ];
    for label in host.split('.') {
        packet.push(label.len() as u8);
        packet.extend(label.bytes());
    }
    packet.extend([0, 0, 1, 0, 1]); // end, type A, class IN
    packet
}

fn parse(packet: &[u8], host: &str) -> Option<Ipv4Addr> {
    if packet.len() < 12 {
        return None;
    }
    let mut at = 12;
    at = skip_name(packet, at)?;
    at += 4; // type and class
    let answers = u16::from_be_bytes([packet[6], packet[7]]) as usize;
    for _ in 0..answers {
        at = skip_name(packet, at)?;
        if at + 10 > packet.len() {
            return None;
        }
        let kind = u16::from_be_bytes([packet[at], packet[at + 1]]);
        let len = u16::from_be_bytes([packet[at + 8], packet[at + 9]]) as usize;
        at += 10;
        let data = packet.get(at..at + len)?;
        if kind == 1 && data.len() == 4 {
            return Some(Ipv4Addr::new(data[0], data[1], data[2], data[3]));
        }
        // A CNAME: look up the name it points at, once.
        if kind == 5 {
            let name = read_name(packet, at).0;
            if !name.is_empty() && !name.eq_ignore_ascii_case(host) {
                return resolve(&name).ok();
            }
        }
        at += len;
    }
    None
}

fn skip_name(packet: &[u8], at: usize) -> Option<usize> {
    let mut at = at;
    let mut jumps = 0;
    loop {
        let len = *packet.get(at)? as usize;
        if len == 0 {
            return Some(at + 1);
        }
        if len & 0xc0 == 0xc0 {
            return Some(at + 2);
        }
        at += 1 + len;
        jumps += 1;
        if jumps > 32 {
            return None;
        }
    }
}

fn read_name(packet: &[u8], mut at: usize) -> (String, usize) {
    let mut labels = Vec::new();
    let mut jumps = 0;
    let mut end = None;
    loop {
        let Some(len) = packet.get(at).copied() else { return (String::new(), at) };
        if len == 0 {
            return (labels.join("."), end.unwrap_or(at + 1));
        }
        if len & 0xc0 == 0xc0 {
            let next = (((len as usize) & 0x3f) << 8) | packet.get(at + 1).copied().unwrap_or(0) as usize;
            if end.is_none() {
                end = Some(at + 2);
            }
            at = next;
            jumps += 1;
            if jumps > 8 {
                return (String::new(), end.unwrap_or(at));
            }
            continue;
        }
        let start = at + 1;
        let label = packet.get(start..start + len as usize).unwrap_or_default();
        labels.push(String::from_utf8_lossy(label).into_owned());
        at = start + len as usize;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_answer_is_read() {
        let mut packet = ask(1, "example.test");
        // One answer: a pointer back to the question name, type A, class IN, ttl, length 4, address.
        packet[7] = 1;
        packet.extend([0xc0, 0x0c, 0, 1, 0, 1, 0, 0, 0, 0, 0, 4, 1, 2, 3, 4]);
        assert_eq!(parse(&packet, "example.test"), Some(Ipv4Addr::new(1, 2, 3, 4)));
    }
}
