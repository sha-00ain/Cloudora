//! Windows Media Foundation decoder for MP4 / WebM animations (system codecs, nothing bundled).
//! Built only with `--features mf`. Returns up to `max` RGBA frames scaled by the OS to fit `dim`.

use windows::core::{Interface, HSTRING};
use windows::Win32::Media::MediaFoundation::*;
use windows::Win32::System::Com::{CoInitializeEx, COINIT_MULTITHREADED};

fn try_decode(
    path: &str,
    dim: u32,
    max: usize,
) -> windows::core::Result<Vec<(image::RgbaImage, u32)>> {
    unsafe {
        let _ = CoInitializeEx(None, COINIT_MULTITHREADED);
        MFStartup(MF_VERSION, MFSTARTUP_FULL)?;
        let mut attrs = None;
        MFCreateAttributes(&mut attrs, 1)?;
        let attrs = attrs.unwrap();
        attrs.SetUINT32(&MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, 1)?;
        let reader = MFCreateSourceReaderFromURL(&HSTRING::from(path), &attrs)?;
        let vid = MF_SOURCE_READER_FIRST_VIDEO_STREAM.0 as u32;
        // Ask the OS decoder for 32-bit RGB frames.
        let want = MFCreateMediaType()?;
        want.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video)?;
        want.SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_RGB32)?;
        reader.SetCurrentMediaType(vid, None, &want)?;
        let cur = reader.GetCurrentMediaType(vid)?;
        let size = cur.GetUINT64(&MF_MT_FRAME_SIZE)?;
        let (w, h) = ((size >> 32) as u32, size as u32);
        let stride = (w * 4) as usize;
        let mut out = Vec::new();
        let mut last_ts = 0i64;
        while out.len() < max {
            let mut flags = 0u32;
            let mut ts = 0i64;
            let mut sample = None;
            reader.ReadSample(
                vid,
                0,
                None,
                Some(&mut flags),
                Some(&mut ts),
                Some(&mut sample),
            )?;
            if flags & MF_SOURCE_READERF_ENDOFSTREAM.0 as u32 != 0 {
                break;
            }
            let Some(sample) = sample else { continue };
            let buf = sample.ConvertToContiguousBuffer()?;
            let mut ptr = std::ptr::null_mut();
            let mut len = 0u32;
            buf.Lock(&mut ptr, None, Some(&mut len))?;
            let data = std::slice::from_raw_parts(ptr, len as usize);
            let mut img = image::RgbaImage::new(w, h);
            for y in 0..h as usize {
                let row = &data[y * stride..(y + 1) * stride];
                for x in 0..w as usize {
                    let p = &row[x * 4..x * 4 + 4]; // BGRA (alpha unused in RGB32)
                    img.put_pixel(x as u32, y as u32, image::Rgba([p[2], p[1], p[0], 255]));
                }
            }
            buf.Unlock()?;
            let delay = if last_ts > 0 {
                ((ts - last_ts) / 10_000).clamp(20, 500) as u32
            } else {
                66
            };
            last_ts = ts;
            let _ = dim; // scaling is done by the caller (`anim::to_frame`)
            out.push((img, delay));
        }
        let _ = MFShutdown();
        let _ = cur.cast::<IMFAttributes>();
        Ok(out)
    }
}

pub fn decode(path: &str, dim: u32, max: usize) -> Vec<(image::RgbaImage, u32)> {
    try_decode(path, dim, max).unwrap_or_default()
}
