//! Picture skies: a sky made of six still pictures, the faces of a cube round the camera (back,
//! down, front, left, right and up), in place of Roblox's own default sky. The idea comes from
//! SpawnTrap (github.com/Spawnorix/SpawnTrap, MIT; see `hlsl/LICENSE-SpawnTrap.txt`).
//!
//! A sky comes in by choosing a folder (`import`). Its six pictures are found by name, either
//! the words (back, front, top...) or Roblox's own (`SkyboxBk`, `sky512_ft`); a folder of such
//! folders adds each one. Each face is kept under rbxcache's data folder, `skies/pictures/<id>`,
//! twice: as a 1024 x 1024 PNG, for the picks on the Skies page and for Rivals, and as the
//! texture Roblox draws, a DDS file laid out exactly as Roblox's own `sky512_*.tex` are (DXT1,
//! 1024 x 1024, all eleven mipmaps), made once at import so applying takes moments.
//!
//! Applying one (`apply`) writes those textures over `PlatformContent/pc/textures/sky/` in every
//! Roblox install and into each launcher's mods folder. Roblox's own textures, and any a mods
//! folder held of the user's own, are kept beside them as `.rbxcache.bak` the first time they are
//! written over, and `turn_off` puts them back. Which sky is on, and the checksum of every
//! texture rbxcache wrote, are kept in `skies/pictures/on.json`, so a texture is only ever taken
//! for rbxcache's when it is one. Roblox reads these textures when it starts, so it is not closed:
//! the sky shows the next time it starts. Only games with no sky of their own show it; an animated
//! sky still draws over it in the games where it draws.
//!
//! Rivals has skies of its own, which it downloads into the cache. `rivals_config` writes a
//! config of `local` rules putting the six faces in place of every Rivals skybox face, kept
//! beside its own copies of the pictures so it outlives the sky it came from; the window adds it
//! as a config, so the cache's originals are kept and switching it off puts the skyboxes back.
//!
//! Author's note:

use anyhow::{bail, Context, Result};
use image::{imageops, RgbaImage};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

/// The faces, in the order Roblox and Rivals give them, each with the words its picture may be
/// named by.
const FACES: [(&str, &[&str]); 6] = [
    ("bk", &["bk", "back"]),
    ("dn", &["dn", "down", "bottom", "bot"]),
    ("ft", &["ft", "front"]),
    ("lf", &["lf", "left"]),
    ("rt", &["rt", "right"]),
    ("up", &["up", "top"]),
];

/// The size of a face, as Roblox's own are.
const SIDE: u32 = 1024;
/// How many pictures are read from one folder at most, so a huge folder is not read whole.
const MOST_FILES: usize = 200;

/// A picture sky kept in rbxcache.
#[derive(Clone, Debug, PartialEq)]
pub struct Picture {
    /// The name of its folder, which is also what it is called.
    pub id: String,
    /// Its front face as a PNG, for its pick.
    pub preview: PathBuf,
}

/// What `on.json` keeps: the sky on the clients, and the checksums of the textures rbxcache
/// wrote, so they are told from Roblox's own and from a mods folder's.
#[derive(Default, Serialize, Deserialize)]
struct On {
    id: String,
    written: Vec<String>,
}

fn store() -> Result<PathBuf> {
    let dir = crate::protection::data_dir()?.join("skies").join("pictures");
    std::fs::create_dir_all(&dir)?;
    Ok(dir)
}

fn on_path() -> Result<PathBuf> {
    Ok(store()?.join("on.json"))
}

fn load_on() -> On {
    on_path().ok().and_then(|p| std::fs::read(p).ok()).and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default()
}

/// The picture sky on the clients, by its id.
pub fn on() -> Option<String> {
    Some(load_on().id).filter(|id| !id.is_empty())
}

/// Every picture sky kept, by name.
pub fn list() -> Vec<Picture> {
    let Ok(dir) = store() else { return Vec::new() };
    let mut out: Vec<Picture> = std::fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.is_dir() && p.file_name().is_some_and(|n| n != "rivals") && FACES.iter().all(|(f, _)| p.join(format!("{f}.dds")).is_file()))
        .map(|p| Picture { id: p.file_name().unwrap().to_string_lossy().into_owned(), preview: p.join("ft.png") })
        .collect();
    out.sort_by_key(|p| p.id.to_lowercase());
    out
}

/// Adds the sky in `folder`, or each sky in the folders inside it. Returns the names added.
pub fn import(folder: &Path) -> Result<Vec<String>> {
    if let Some(faces) = find_faces(folder) {
        return Ok(vec![keep(folder, &faces)?]);
    }
    let mut added = Vec::new();
    let mut dirs: Vec<PathBuf> = std::fs::read_dir(folder)?.flatten().map(|e| e.path()).filter(|p| p.is_dir()).collect();
    dirs.sort();
    for dir in dirs {
        if let Some(faces) = find_faces(&dir) {
            added.push(keep(&dir, &faces)?);
        }
    }
    if added.is_empty() {
        bail!(
            "No sky found in {}. A sky is a folder of six pictures named after their sides: back, down, front, left, right and up \
             (or Roblox's names, such as SkyboxBk).",
            folder.display()
        );
    }
    Ok(added)
}

/// The six pictures in `dir`, by face, if it holds a sky: each face's picture is the one whose
/// name has one of its words in it, standing alone or at the end (`SkyboxBk`, `sky_left`).
fn find_faces(dir: &Path) -> Option<[PathBuf; 6]> {
    let files: Vec<PathBuf> = std::fs::read_dir(dir)
        .ok()?
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            p.extension().is_some_and(|x| ["png", "jpg", "jpeg", "bmp", "webp", "tex", "dds"].contains(&x.to_string_lossy().to_lowercase().as_str()))
        })
        .take(MOST_FILES)
        .collect();
    let words = |p: &PathBuf| -> Vec<String> {
        let stem = p.file_stem().map(|s| s.to_string_lossy().to_lowercase()).unwrap_or_default();
        stem.split(|c: char| !c.is_ascii_alphabetic()).filter(|w| !w.is_empty()).map(str::to_string).collect()
    };
    let mut found = Vec::with_capacity(6);
    for (_, names) in FACES {
        let hit = files.iter().find(|f| {
            words(f).iter().any(|w| names.iter().any(|n| w == n || (n.len() > 2 && w.ends_with(n)) || w.ends_with(&format!("skybox{n}"))))
        })?;
        found.push(hit.clone());
    }
    let mut distinct = found.clone();
    distinct.sort();
    distinct.dedup();
    (distinct.len() == 6).then(|| found.try_into().ok()).flatten()
}

/// A face's picture, as Roblox's own come (a DDS) or any picture the image library reads.
fn read_face(path: &Path) -> Result<RgbaImage> {
    let bytes = std::fs::read(path).with_context(|| format!("reading {}", path.display()))?;
    if bytes.starts_with(b"DDS ") {
        return read_dds(&bytes).with_context(|| format!("{} is a DDS this build cannot read", path.display()));
    }
    Ok(image::load_from_memory(&bytes).with_context(|| format!("{} is not a picture this build can read", path.display()))?.to_rgba8())
}

/// The largest picture in a DXT1 or DXT5 DDS file.
fn read_dds(bytes: &[u8]) -> Option<RgbaImage> {
    let word = |at: usize| Some(u32::from_le_bytes(bytes.get(at..at + 4)?.try_into().ok()?));
    let (height, width) = (word(12)? as usize, word(16)? as usize);
    let format = match bytes.get(84..88)? {
        b"DXT1" => texpresso::Format::Bc1,
        b"DXT5" => texpresso::Format::Bc3,
        _ => return None,
    };
    if width == 0 || height == 0 || width > 8192 || height > 8192 {
        return None;
    }
    let data = bytes.get(128..128 + format.compressed_size(width, height))?;
    let mut rgba = vec![0u8; width * height * 4];
    format.decompress(data, width, height, &mut rgba);
    RgbaImage::from_raw(width as u32, height as u32, rgba)
}

/// Keeps the sky whose faces are `faces` under a free name taken from `source`'s, and returns it.
fn keep(source: &Path, faces: &[PathBuf; 6]) -> Result<String> {
    let pictures: Vec<RgbaImage> = faces.iter().map(|f| read_face(f)).collect::<Result<_>>()?;
    let base: String = source
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default()
        .chars()
        .filter(|c| c.is_alphanumeric() || " -_'().".contains(*c))
        .collect::<String>()
        .trim()
        .trim_matches('.')
        .chars()
        .take(40)
        .collect();
    let base = if base.is_empty() || base.eq_ignore_ascii_case("rivals") { "Picture sky".to_string() } else { base };
    let root = store()?;
    let mut id = base.clone();
    for n in 2.. {
        if !root.join(&id).exists() {
            break;
        }
        id = format!("{base} {n}");
    }
    // Made aside and moved into place, so a half-made sky is never listed.
    let partial = root.join(format!(".{id}.part"));
    let _ = std::fs::remove_dir_all(&partial);
    std::fs::create_dir_all(&partial)?;
    let made = (|| -> Result<()> {
        for ((face, _), picture) in FACES.iter().zip(&pictures) {
            let square = imageops::resize(picture, SIDE, SIDE, imageops::FilterType::Triangle);
            square.save(partial.join(format!("{face}.png")))?;
            std::fs::write(partial.join(format!("{face}.dds")), dds(&square))?;
        }
        Ok(())
    })();
    if let Err(e) = made.and_then(|()| std::fs::rename(&partial, root.join(&id)).map_err(Into::into)) {
        let _ = std::fs::remove_dir_all(&partial);
        return Err(e);
    }
    Ok(id)
}

/// `picture` (SIDE x SIDE) as Roblox keeps a sky face: a DDS of DXT1 blocks with every mipmap,
/// its header as Roblox's own (written by NVIDIA's texture tools).
fn dds(picture: &RgbaImage) -> Vec<u8> {
    let levels = SIDE.ilog2() + 1;
    let mut out = Vec::with_capacity(700_000);
    out.extend(b"DDS ");
    let mut header = [0u32; 31];
    header[0] = 124; // its size
    header[1] = 0x000a_1007; // caps, height, width, pixel format, mipmap count, linear size
    header[2] = SIDE;
    header[3] = SIDE;
    header[4] = (SIDE / 4) * (SIDE / 4) * 8; // the largest level's size
    header[6] = levels;
    header[14] = u32::from_le_bytes(*b"UVER");
    header[16] = u32::from_le_bytes(*b"NVTT");
    header[17] = 0x0002_0100;
    header[18] = 32; // the pixel format's size
    header[19] = 4; // it is named by a FourCC
    header[20] = u32::from_le_bytes(*b"DXT1");
    header[26] = 0x0040_1008; // a texture with mipmaps
    out.extend(header.iter().flat_map(|w| w.to_le_bytes()));
    let params = texpresso::Params { algorithm: texpresso::Algorithm::RangeFit, ..Default::default() };
    let mut level = picture.clone();
    for i in 0..levels {
        if i > 0 {
            let side = (SIDE >> i).max(1);
            level = imageops::resize(&level, side, side, imageops::FilterType::Triangle);
        }
        let (w, h) = (level.width() as usize, level.height() as usize);
        let mut blocks = vec![0u8; texpresso::Format::Bc1.compressed_size(w, h)];
        texpresso::Format::Bc1.compress(level.as_raw(), w, h, params, &mut blocks);
        out.extend(blocks);
    }
    out
}

/// Removes a picture sky from rbxcache. One that is on stays on the clients until another is
/// applied or it is turned off.
pub fn remove(id: &str) -> Result<()> {
    let root = store()?;
    let dir = root.join(id);
    // Only a folder straight inside the store, by a name list() would give.
    if id.is_empty() || id.contains(['/', '\\']) || id.starts_with('.') || id == "rivals" || dir.parent() != Some(root.as_path()) {
        bail!("'{id}' is not a picture sky");
    }
    std::fs::remove_dir_all(&dir).with_context(|| format!("removing {}", dir.display()))
}

#[cfg_attr(not(windows), allow(dead_code))]
fn digest(data: &[u8]) -> String {
    use md5::{Digest, Md5};
    Md5::digest(data).iter().map(|b| format!("{b:02x}")).collect()
}

/// Where the sky textures go under an install or a mods folder.
#[cfg(windows)]
fn sky_folder(root: &Path) -> PathBuf {
    root.join("PlatformContent").join("pc").join("textures").join("sky")
}

#[cfg(windows)]
fn backup_of(path: &Path) -> PathBuf {
    PathBuf::from(format!("{}.rbxcache.bak", path.display()))
}

/// Every folder the sky textures go into: each install's, and each launcher's mods folder once.
#[cfg(windows)]
fn targets() -> Result<Vec<PathBuf>> {
    let clients = super::install::find_clients()?;
    if clients.is_empty() {
        bail!("Could not find any Roblox install.");
    }
    let mut out: Vec<PathBuf> = Vec::new();
    for client in &clients {
        for root in client.mods.iter().chain([&client.install]) {
            let folder = sky_folder(root);
            if !out.contains(&folder) {
                out.push(folder);
            }
        }
    }
    Ok(out)
}

/// Puts the picture sky `id` in every Roblox client in place of Roblox's own sky. What was there
/// is kept beside it the first time, unless rbxcache wrote it.
pub fn apply(id: &str) -> Result<String> {
    #[cfg(not(windows))]
    {
        let _ = id;
        bail!("Picture skies are only available on Windows")
    }
    #[cfg(windows)]
    {
        let dir = store()?.join(id);
        let faces: Vec<(&str, Vec<u8>)> = FACES
            .iter()
            .map(|(f, _)| Ok((*f, std::fs::read(dir.join(format!("{f}.dds"))).with_context(|| format!("'{id}' is missing its {f} face"))?)))
            .collect::<Result<_>>()?;
        let mut on = load_on();
        for (_, data) in &faces {
            let sum = digest(data);
            if !on.written.contains(&sum) {
                on.written.push(sum);
            }
        }
        let mut done = 0;
        let mut problems = Vec::new();
        for folder in targets()? {
            let result = (|| -> Result<()> {
                std::fs::create_dir_all(&folder)?;
                for (face, data) in &faces {
                    let target = folder.join(format!("sky512_{face}.tex"));
                    let backup = backup_of(&target);
                    // What was there is kept once, unless rbxcache put it there.
                    if !backup.exists() {
                        if let Ok(old) = std::fs::read(&target) {
                            if !on.written.contains(&digest(&old)) {
                                crate::originals::write_atomically(&backup, &old)?;
                            }
                        }
                    }
                    crate::originals::write_atomically(&target, data)?;
                }
                Ok(())
            })();
            match result {
                Ok(()) => done += 1,
                Err(e) => problems.push(format!("{}: {e:#}", folder.display())),
            }
        }
        on.id = id.to_string();
        crate::originals::write_atomically(&on_path()?, &serde_json::to_vec_pretty(&on)?)?;
        crate::log::write(&format!("picture sky '{id}' written to {done} places; {} could not be", problems.len()));
        let mut message =
            format!("Put the picture sky '{id}' in every Roblox client. It shows the next time Roblox starts, in games with no sky of their own.");
        if !problems.is_empty() {
            message += &format!("\nCould not write to:\n{}", problems.join("\n"));
        }
        Ok(message)
    }
}

/// Puts Roblox's own sky back in every client: what was kept is put back, and where nothing was
/// kept a texture rbxcache wrote is removed (a mods folder then falls back on the install's).
pub fn turn_off() -> Result<String> {
    #[cfg(not(windows))]
    {
        bail!("Picture skies are only available on Windows")
    }
    #[cfg(windows)]
    {
        let on = load_on();
        let mut problems = Vec::new();
        for folder in targets()? {
            for (face, _) in FACES {
                let target = folder.join(format!("sky512_{face}.tex"));
                let backup = backup_of(&target);
                let result = (|| -> Result<()> {
                    if let Ok(old) = std::fs::read(&backup) {
                        crate::originals::write_atomically(&target, &old)?;
                        std::fs::remove_file(&backup)?;
                    } else if std::fs::read(&target).is_ok_and(|d| on.written.contains(&digest(&d))) {
                        std::fs::remove_file(&target)?;
                    }
                    Ok(())
                })();
                if let Err(e) = result {
                    problems.push(format!("{}: {e:#}", target.display()));
                }
            }
        }
        if !problems.is_empty() {
            bail!("Could not put Roblox's own sky back everywhere (close Roblox and try again):\n{}", problems.join("\n"));
        }
        let _ = std::fs::remove_file(on_path()?);
        Ok("Roblox's own sky is back in every client. It shows the next time Roblox starts.".into())
    }
}

/// Writes the config that puts picture sky `id` over every Rivals skybox, and returns its path.
/// Its pictures are copied beside it, so it keeps working if the sky is removed from rbxcache.
pub fn rivals_config(id: &str) -> Result<PathBuf> {
    let source = store()?.join(id);
    let dir = store()?.join("rivals");
    std::fs::create_dir_all(&dir)?;
    for (face, _) in FACES {
        let data = std::fs::read(source.join(format!("{face}.png"))).with_context(|| format!("'{id}' is missing its {face} face"))?;
        crate::originals::write_atomically(&dir.join(format!("{face}.png")), &data)?;
    }
    let mut rules = Vec::new();
    for sky in crate::config::RIVALS_SKIES {
        let mut seen = Vec::new();
        for ((face, _), asset) in FACES.iter().zip(sky.faces) {
            // A Rivals sky that uses one picture for several sides gets the first of them.
            if seen.contains(&asset) {
                continue;
            }
            seen.push(asset);
            rules.push(serde_json::json!({
                "name": format!("{} {face}", sky.name),
                "replace_ids": [asset],
                "mode": "local",
                "enabled": true,
                "local_path": format!("{face}.png"),
            }));
        }
    }
    let path = dir.join("Picture sky in Rivals.json");
    crate::originals::write_atomically(&path, &serde_json::to_vec_pretty(&serde_json::json!({ "replacement_rules": rules }))?)?;
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Faces are found by their words or Roblox's names, not by a word in the middle of another,
    /// and a folder short of one face, or using one picture twice, holds no sky.
    #[test]
    fn faces_are_found_by_name() {
        let dir = std::env::temp_dir().join(format!("rbxcache-faces-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        for name in ["SkyboxBk.png", "SkyboxDn.png", "sky_front.jpg", "Left.png", "right.webp", "notes.txt", "backstory.png"] {
            std::fs::write(dir.join(name), b"").unwrap();
        }
        assert!(find_faces(&dir).is_none(), "five faces are not a sky");
        std::fs::write(dir.join("top.png"), b"").unwrap();
        let faces = find_faces(&dir).unwrap();
        let names: Vec<String> = faces.iter().map(|f| f.file_name().unwrap().to_string_lossy().into_owned()).collect();
        assert_eq!(names, ["SkyboxBk.png", "SkyboxDn.png", "sky_front.jpg", "Left.png", "right.webp", "top.png"]);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// The whole round in a made-up Roblox folder: a sky is imported from a folder of pictures,
    /// put into an install that has Roblox's own sky and a mods folder that has one of the user's
    /// own, written over again by another, and turned off, which puts both back as they were; and
    /// the Rivals config names every Rivals face with a picture beside it. It points LOCALAPPDATA
    /// elsewhere for the whole test process, so it is run by hand and alone:
    /// `cargo test --release -- --ignored --test-threads 1 a_picture_sky_goes_in`.
    #[cfg(windows)]
    #[test]
    #[ignore]
    fn a_picture_sky_goes_in_and_comes_back_out() {
        let local = std::env::temp_dir().join(format!("rbxcache-pictures-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&local);
        let install = local.join("Roblox/Versions/version-2c6fd5e09aaf4cfa");
        let mods = local.join("Bloxstrap/Modifications");
        let bloxstrap = local.join("Bloxstrap/Versions/version-2c6fd5e09aaf4cfa");
        for dir in [&install, &bloxstrap] {
            std::fs::create_dir_all(dir).unwrap();
            std::fs::write(dir.join("RobloxPlayerBeta.exe"), b"").unwrap();
            std::fs::create_dir_all(sky_folder(dir)).unwrap();
            for (face, _) in FACES {
                std::fs::write(sky_folder(dir).join(format!("sky512_{face}.tex")), format!("roblox {face}")).unwrap();
            }
        }
        std::fs::create_dir_all(sky_folder(&mods)).unwrap();
        std::fs::write(sky_folder(&mods).join("sky512_up.tex"), b"the user's own").unwrap();
        // SAFETY: this test is run on its own, so nothing else reads the environment meanwhile.
        unsafe { std::env::set_var("LOCALAPPDATA", &local) };

        let source = local.join("My Sky");
        std::fs::create_dir_all(&source).unwrap();
        for (i, name) in ["back", "down", "front", "left", "right", "up"].iter().enumerate() {
            RgbaImage::from_pixel(64, 64, image::Rgba([i as u8 * 40, 100, 200, 255])).save(source.join(format!("{name}.png"))).unwrap();
        }
        assert_eq!(import(&source).unwrap(), ["My Sky"]);
        assert_eq!(import(&source).unwrap(), ["My Sky 2"], "a second import gets a free name");
        assert_eq!(list().iter().map(|p| p.id.as_str()).collect::<Vec<_>>(), ["My Sky", "My Sky 2"]);

        apply("My Sky").unwrap();
        assert_eq!(on().as_deref(), Some("My Sky"));
        for folder in [sky_folder(&install), sky_folder(&mods), sky_folder(&bloxstrap)] {
            for (face, _) in FACES {
                let written = std::fs::read(folder.join(format!("sky512_{face}.tex"))).unwrap();
                assert_eq!(written.len(), 699_192, "{}", folder.display());
            }
        }
        // Another sky over it keeps the first backups, which are Roblox's and the user's own.
        apply("My Sky 2").unwrap();
        assert_eq!(std::fs::read(backup_of(&sky_folder(&install).join("sky512_ft.tex"))).unwrap(), b"roblox ft");
        assert_eq!(std::fs::read(backup_of(&sky_folder(&mods).join("sky512_up.tex"))).unwrap(), b"the user's own");

        let config = rivals_config("My Sky 2").unwrap();
        let rules = crate::config::load(&config).unwrap();
        let named: std::collections::HashSet<u64> = rules
            .iter()
            .flat_map(|r| r.targets.iter())
            .filter_map(|t| match t {
                crate::config::Target::Asset(id) => Some(*id),
                _ => None,
            })
            .collect();
        assert!(crate::config::RIVALS_SKYBOX_IDS.iter().all(|id| named.contains(id)), "every Rivals face is replaced");
        remove("My Sky 2").unwrap();
        assert!(crate::config::load(&config).is_ok(), "the Rivals config keeps its own pictures");

        turn_off().unwrap();
        assert_eq!(on(), None);
        for dir in [&install, &bloxstrap] {
            for (face, _) in FACES {
                assert_eq!(std::fs::read(sky_folder(dir).join(format!("sky512_{face}.tex"))).unwrap(), format!("roblox {face}").into_bytes());
                assert!(!backup_of(&sky_folder(dir).join(format!("sky512_{face}.tex"))).exists());
            }
        }
        assert_eq!(std::fs::read(sky_folder(&mods).join("sky512_up.tex")).unwrap(), b"the user's own");
        assert!(!sky_folder(&mods).join("sky512_ft.tex").exists(), "what rbxcache put in the mods folder is gone");
        assert!(remove("../escape").is_err() && remove("rivals").is_err());
        let _ = std::fs::remove_dir_all(&local);
    }

    /// A face comes out as Roblox's own do: the same header, the same size, and it reads back as
    /// the picture it was made from.
    #[test]
    fn a_face_is_laid_out_as_roblox_own() {
        let picture = RgbaImage::from_fn(SIDE, SIDE, |x, y| image::Rgba([(x / 4) as u8, (y / 4) as u8, 128, 255]));
        let made = dds(&picture);
        assert_eq!(made.len(), 699_192, "1024 x 1024 DXT1 with eleven mipmaps, as Roblox's are");
        // The first 128 bytes of Roblox's own sky512_ft.tex (version-4ea8e85481e34f46).
        let roblox = concat!(
            "444453207c00000007100a00000400000004000000000800000000000b000000",
            "0000000000000000000000000000000000000000000000000000000055564552",
            "000000004e565454000102002000000004000000445854310000000000000000",
            "0000000000000000000000000810400000000000000000000000000000000000"
        );
        let head: String = made[..128].iter().map(|b| format!("{b:02x}")).collect();
        assert_eq!(head, roblox);
        let back = read_dds(&made).unwrap();
        let p = back.get_pixel(512, 256);
        assert!((i32::from(p[0]) - 128).abs() < 12 && (i32::from(p[1]) - 64).abs() < 12, "{p:?}");
    }
}
