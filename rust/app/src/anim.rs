//! Animated GIF / WebP / MP4 / WebM for the Windows client.
//!
//! GIF and animated WebP are decoded by the `image` crate that is already linked.
//! MP4 and WebM use the operating-system decoder (Windows Media Foundation) from `mf.rs`,
//! compiled in with the `mf` cargo feature. Only the two newest animated messages play; the rest
//! show their first frame, so memory stays small (frames are scaled down to `MAX_DIM`).

use crate::{MainWindow, MsgRow};
use slint::{Image, Model, Rgba8Pixel, SharedPixelBuffer};
use std::cell::RefCell;
use std::io::{BufReader, Read};
use std::time::{Duration, Instant};

const MAX_DIM: u32 = 240;
const MAX_FRAMES: usize = 60;
const MAX_PLAYERS: usize = 2;
const FIRST_CACHE: usize = 24;

pub struct Frame {
    pub buf: SharedPixelBuffer<Rgba8Pixel>,
    pub delay_ms: u32,
}

struct Player {
    id: String,
    frames: Vec<Frame>,
    idx: usize,
    due: Instant,
}

#[derive(Default)]
struct Anims {
    players: Vec<Player>,
    firsts: Vec<(String, Image)>,
}

thread_local! {
    static ANIMS: RefCell<Anims> = RefCell::new(Anims::default());
}

/// True when MP4/WebM can be decoded in this build.
pub const fn video_supported() -> bool {
    cfg!(feature = "mf")
}

fn to_frame(img: image::RgbaImage, delay_ms: u32) -> Frame {
    let (w, h) = img.dimensions();
    let img = if w.max(h) > MAX_DIM {
        let k = MAX_DIM as f32 / w.max(h) as f32;
        let (nw, nh) = (
            ((w as f32 * k) as u32).max(1),
            ((h as f32 * k) as u32).max(1),
        );
        image::imageops::resize(&img, nw, nh, image::imageops::FilterType::Triangle)
    } else {
        img
    };
    let mut buf = SharedPixelBuffer::<Rgba8Pixel>::new(img.width(), img.height());
    buf.make_mut_bytes().copy_from_slice(img.as_raw());
    Frame {
        buf,
        delay_ms: delay_ms.max(20),
    }
}

fn from_frames(frames: image::Frames<'_>, max: usize) -> Vec<Frame> {
    let mut out = Vec::new();
    for f in frames.take(max).flatten() {
        let (n, d) = f.delay().numer_denom_ms();
        let ms = if d == 0 { 100 } else { n / d };
        out.push(to_frame(f.into_buffer(), ms));
    }
    out
}

/// Decodes up to `max` frames (1 = first frame only).
pub fn decode(path: &str, max: usize) -> Vec<Frame> {
    use image::AnimationDecoder;
    let Ok(mut file) = std::fs::File::open(path) else {
        return Vec::new();
    };
    let mut head = [0u8; 12];
    if file.read_exact(&mut head).is_err() {
        return Vec::new();
    }
    let Ok(file) = std::fs::File::open(path) else {
        return Vec::new();
    };
    let reader = BufReader::new(file);
    if &head[..4] == b"GIF8" {
        match image::codecs::gif::GifDecoder::new(reader) {
            Ok(d) => from_frames(d.into_frames(), max),
            Err(_) => Vec::new(),
        }
    } else if &head[..4] == b"RIFF" && &head[8..12] == b"WEBP" {
        match image::codecs::webp::WebPDecoder::new(reader) {
            Ok(d) => from_frames(d.into_frames(), max),
            Err(_) => Vec::new(),
        }
    } else {
        decode_video(path, max)
    }
}

#[cfg(feature = "mf")]
fn decode_video(path: &str, max: usize) -> Vec<Frame> {
    crate::mf::decode(path, MAX_DIM, max)
        .into_iter()
        .map(|(img, ms)| to_frame(img, ms))
        .collect()
}

#[cfg(not(feature = "mf"))]
fn decode_video(_path: &str, _max: usize) -> Vec<Frame> {
    Vec::new()
}

/// Keeps players only for the ids in `active` (newest animated messages first).
pub fn set_active(active: &[String]) {
    ANIMS.with(|a| {
        let mut a = a.borrow_mut();
        a.players.retain(|p| active.contains(&p.id));
    });
}

/// Current picture of an animated message, starting a player when it is one of the active ones.
pub fn image(id: &str, path: &str, active: &[String]) -> Option<Image> {
    if path.is_empty() {
        return None;
    }
    ANIMS.with(|a| {
        let mut a = a.borrow_mut();
        if let Some(p) = a.players.iter().find(|p| p.id == id) {
            return Some(Image::from_rgba8(p.frames[p.idx].buf.clone()));
        }
        let play =
            active.iter().take(MAX_PLAYERS).any(|x| x == id) && a.players.len() < MAX_PLAYERS;
        if play {
            let frames = decode(path, MAX_FRAMES);
            if let Some(first) = frames.first() {
                let img = Image::from_rgba8(first.buf.clone());
                if frames.len() > 1 {
                    let due = Instant::now() + Duration::from_millis(first.delay_ms as u64);
                    a.players.push(Player {
                        id: id.to_string(),
                        frames,
                        idx: 0,
                        due,
                    });
                }
                return Some(img);
            }
            return None;
        }
        if let Some((_, img)) = a.firsts.iter().find(|(p, _)| p == path) {
            return Some(img.clone());
        }
        let frames = decode(path, 1);
        let img = Image::from_rgba8(frames.first()?.buf.clone());
        if a.firsts.len() >= FIRST_CACHE {
            a.firsts.remove(0);
        }
        a.firsts.push((path.to_string(), img.clone()));
        Some(img)
    })
}

/// Advances due players and pushes the new frame into the matching message row.
pub fn tick(ui: &MainWindow) {
    let now = Instant::now();
    let updates: Vec<(String, Image)> = ANIMS.with(|a| {
        let mut a = a.borrow_mut();
        let mut out = Vec::new();
        for p in a.players.iter_mut() {
            if now >= p.due {
                p.idx = (p.idx + 1) % p.frames.len();
                let f = &p.frames[p.idx];
                p.due = now + Duration::from_millis(f.delay_ms as u64);
                out.push((p.id.clone(), Image::from_rgba8(f.buf.clone())));
            }
        }
        out
    });
    if updates.is_empty() {
        return;
    }
    let model = ui.get_messages();
    let Some(vm) = model.as_any().downcast_ref::<slint::VecModel<MsgRow>>() else {
        return;
    };
    for (id, img) in updates {
        if let Some(i) =
            (0..vm.row_count()).find(|&i| vm.row_data(i).is_some_and(|r| r.id == id.as_str()))
        {
            if let Some(mut r) = vm.row_data(i) {
                r.img = img;
                vm.set_row_data(i, r);
            }
        }
    }
}
