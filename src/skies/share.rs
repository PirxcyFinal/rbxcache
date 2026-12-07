//! Sharing a setup: a built-in sky, its settings and the look, written to one `.pirxcy` file a
//! friend can open. It rides the same file (a renamed zip with an `info.json`) and the same open
//! flow as a custom sky (see [`custom`](super::custom)), told apart by its `info.json` saying
//! `"type": "setup"` instead of `"sky"`. A setup names a built-in sky rather than carrying any
//! HLSL, so it stays small and cannot run code someone wrote.
//!
//! [`read`] takes a setup out of a file's bytes and [`write`] makes the bytes; [`is_setup`] peeks
//! whether a `.pirxcy` is a setup rather than a sky, so [`offer_sky`](crate::gui) can route it.
//! A setup from anyone is untrusted, but what it sets is made safe where it is used: [`tune`]
//! sets only names a sky has, to finite values, and [`look::changed`] keeps only real settings
//! within their range, so a bad file can at worst pick odd but harmless settings.
//!
//! Author's note:

use super::Options;
use crate::zip::{unzip_file, zip_files, LARGEST};
use anyhow::{bail, Context, Result};
use serde::{Deserialize, Serialize};

/// A shared setup: a built-in sky by its short name, its settings, and the look, as one file
/// names them.
#[derive(Clone, Debug, PartialEq)]
pub struct Shared {
    pub name: String,
    pub author: String,
    /// The sky's short name (a built-in one; `off` for the look alone).
    pub sky: String,
    pub options: Options,
    pub look: Options,
    pub match_look: bool,
}

/// The `info.json` of a setup file.
#[derive(Serialize, Deserialize)]
struct Info {
    #[serde(rename = "type")]
    kind: String,
    name: String,
    #[serde(default)]
    author: String,
    setup: Setup,
}

#[derive(Serialize, Deserialize)]
struct Setup {
    sky: String,
    #[serde(default)]
    options: Options,
    #[serde(default)]
    look: Options,
    #[serde(default)]
    match_look: bool,
}

/// Whether `data` (a `.pirxcy`'s bytes) is a shared setup rather than a custom sky.
pub fn is_setup(data: &[u8]) -> bool {
    unzip_file(data, "info.json", 1 << 20)
        .ok()
        .and_then(|bytes| serde_json::from_slice::<serde_json::Value>(&bytes).ok())
        .is_some_and(|v| v.get("type").and_then(|t| t.as_str()) == Some("setup"))
}

/// The setup a file holds, checked: its `info.json` reads, it is a setup, and it names a sky this
/// build knows (a built-in one, or `off` for the look alone).
pub fn read(data: &[u8]) -> Result<Shared> {
    if data.len() > LARGEST {
        bail!("the file is too big to be a shared setup");
    }
    let bytes = unzip_file(data, "info.json", 1 << 20).context("taking info.json out of the file")?;
    let info: Info = serde_json::from_slice(&bytes).context("reading info.json")?;
    if info.kind != "setup" {
        bail!("this .pirxcy is not a shared setup");
    }
    let known = super::Effect::from_name(&info.setup.sky).is_some_and(|e| !matches!(e, super::Effect::Custom | super::Effect::Gif));
    if !known {
        bail!("it is a setup for '{}', a sky this version does not have", info.setup.sky);
    }
    let name = info.name.trim();
    if name.is_empty() || name.len() > 80 {
        bail!("a shared setup needs a name of up to 80 characters");
    }
    Ok(Shared {
        name: name.to_string(),
        author: info.author.chars().take(80).collect(),
        sky: info.setup.sky,
        options: info.setup.options,
        look: info.setup.look,
        match_look: info.setup.match_look,
    })
}

/// A `.pirxcy` holding `setup`.
pub fn write(setup: &Shared) -> Vec<u8> {
    let info = Info {
        kind: "setup".to_string(),
        name: setup.name.clone(),
        author: setup.author.clone(),
        setup: Setup { sky: setup.sky.clone(), options: setup.options.clone(), look: setup.look.clone(), match_look: setup.match_look },
    };
    let json = serde_json::to_vec_pretty(&info).expect("the setup serialises");
    zip_files(&[("info.json".to_string(), json)])
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A setup written out reads back the same, and a sky this build does not know, or a file that
    /// is not a setup, is refused.
    #[test]
    fn a_setup_round_trips() {
        let shared = Shared {
            name: "My night".to_string(),
            author: "pirxcy".to_string(),
            sky: "neotokyo".to_string(),
            options: Options::from([("RAIN".to_string(), vec![0.6])]),
            look: Options::from([("TONE".to_string(), vec![1.0])]),
            match_look: true,
        };
        let data = write(&shared);
        assert!(is_setup(&data));
        assert_eq!(read(&data).unwrap(), shared);

        let mut bad = shared.clone();
        bad.sky = "nosuchsky".to_string();
        assert!(read(&write(&bad)).is_err());
        // A custom sky's file is not taken for a setup.
        let not_setup = zip_files(&[("info.json".to_string(), br#"{"type":"sky","name":"x"}"#.to_vec())]);
        assert!(!is_setup(&not_setup) && read(&not_setup).is_err());
    }
}
