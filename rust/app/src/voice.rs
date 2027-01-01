//! Voice messages on Windows without bundling a codec:
//! recording uses the system MCI wave recorder (winmm.dll, always present); encoding to the
//! OGG/Opus that Telegram needs is done by the small optional "voice" add-on (`opusenc.exe`),
//! downloaded on demand from inside the app.

use std::path::{Path, PathBuf};
use std::time::Instant;

#[cfg(windows)]
mod sys {
    #[link(name = "winmm")]
    extern "system" {
        pub fn mciSendStringW(cmd: *const u16, ret: *mut u16, len: u32, cb: isize) -> u32;
    }

    pub fn mci(cmd: &str) -> bool {
        let w: Vec<u16> = cmd.encode_utf16().chain(Some(0)).collect();
        // SAFETY: `w` is NUL-terminated and outlives the call; no return buffer is requested.
        unsafe { mciSendStringW(w.as_ptr(), std::ptr::null_mut(), 0, 0) == 0 }
    }
}

#[cfg(not(windows))]
mod sys {
    pub fn mci(_cmd: &str) -> bool {
        false
    }
}

pub struct Recording {
    started: Instant,
}

/// Starts recording 16 kHz mono 16-bit audio from the default microphone.
pub fn start() -> Option<Recording> {
    let _ = sys::mci("close cloudorarec");
    let ok = sys::mci("open new type waveaudio alias cloudorarec")
        && sys::mci("set cloudorarec bitspersample 16")
        && sys::mci("set cloudorarec samplespersec 16000")
        && sys::mci("set cloudorarec channels 1")
        && sys::mci("record cloudorarec");
    if !ok {
        let _ = sys::mci("close cloudorarec");
        return None;
    }
    Some(Recording {
        started: Instant::now(),
    })
}

impl Recording {
    /// Stops and saves a WAV file; returns the duration in seconds.
    pub fn finish(self, wav: &Path) -> Option<i64> {
        let secs = self.started.elapsed().as_secs() as i64;
        let _ = sys::mci("stop cloudorarec");
        let ok = sys::mci(&format!("save cloudorarec \"{}\"", wav.display()));
        let _ = sys::mci("close cloudorarec");
        (ok && wav.is_file()).then_some(secs.max(1))
    }
}

/// Converts the WAV to OGG/Opus with the add-on encoder.
pub fn encode(opusenc: &Path, wav: &Path) -> Option<PathBuf> {
    let out = wav.with_extension("ogg");
    let mut cmd = std::process::Command::new(opusenc);
    cmd.args(["--quiet", "--speech", "--bitrate", "24"])
        .arg(wav)
        .arg(&out)
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000);
    }
    let ok = cmd.status().is_ok_and(|s| s.success());
    let _ = std::fs::remove_file(wav);
    (ok && out.is_file()).then_some(out)
}
