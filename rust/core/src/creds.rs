//! Build-time obfuscation of the Telegram API id/hash.
//!
//! The repository never contains the hash (it lives in GitHub secrets). The release build embeds
//! it as `CLOUDORA_OBF`: a random per-build salt plus the text `id:hash` XOR-ed with a SHA-256
//! keystream, so `strings`/grep/secret scanners find nothing readable. A determined reverse
//! engineer can still recover it from a running app (true of every Telegram client), this only
//! removes the cheap ways. The encoder is `scripts/ci/obfuscate_creds.py`.

use crate::sha256::{hex, sha256};

const PEPPER: &[u8] = b"cloudora/creds/v1";

fn keystream(salt: &[u8], len: usize) -> Vec<u8> {
    let mut out = Vec::with_capacity(len + 32);
    let mut i = 0u32;
    while out.len() < len {
        let mut block = salt.to_vec();
        block.extend_from_slice(PEPPER);
        block.extend_from_slice(&i.to_be_bytes());
        out.extend_from_slice(&sha256(&block));
        i += 1;
    }
    out.truncate(len);
    out
}

fn unhex(s: &str) -> Option<Vec<u8>> {
    if s.len() & 1 == 1 {
        return None;
    }
    (0..s.len() / 2)
        .map(|i| u8::from_str_radix(s.get(2 * i..2 * i + 2)?, 16).ok())
        .collect()
}

/// `salt(16) || (payload || sha256(payload)[..4]) XOR keystream`, as hex.
pub fn encode(salt: &[u8; 16], id: i64, hash: &str) -> String {
    let payload = format!("{id}:{hash}").into_bytes();
    let mut body = payload.clone();
    body.extend_from_slice(&sha256(&payload)[..4]);
    let ks = keystream(salt, body.len());
    let mut out = salt.to_vec();
    out.extend(body.iter().zip(ks).map(|(b, k)| b ^ k));
    hex(&out)
}

/// Returns `(api_id, api_hash)`; `None` when the text is not a valid blob.
pub fn decode(blob: &str) -> Option<(i64, String)> {
    let raw = unhex(blob.trim())?;
    if raw.len() < 16 + 3 + 4 {
        return None;
    }
    let (salt, cipher) = raw.split_at(16);
    let ks = keystream(salt, cipher.len());
    let body: Vec<u8> = cipher.iter().zip(ks).map(|(c, k)| c ^ k).collect();
    let (payload, check) = body.split_at(body.len() - 4);
    if sha256(payload)[..4] != *check {
        return None;
    }
    let text = String::from_utf8(payload.to_vec()).ok()?;
    let (id, hash) = text.split_once(':')?;
    Some((id.parse().ok()?, hash.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trip_and_tamper() {
        let salt = [7u8; 16];
        let blob = encode(&salt, 12345, "0123456789abcdef0123456789abcdef");
        assert!(
            !blob.contains("0123456789abcdef"),
            "hash must not be readable"
        );
        assert_eq!(
            decode(&blob),
            Some((12345, "0123456789abcdef0123456789abcdef".to_string()))
        );
        let mut bad = blob.clone();
        bad.replace_range(40..42, "00");
        assert_eq!(decode(&bad), None);
        assert_eq!(decode("zz"), None);
        assert_eq!(decode(""), None);
    }

    /// Produced by `scripts/ci/obfuscate_creds.py` with the same salt: both must agree.
    #[test]
    fn python_encoder_vector() {
        let blob = include_str!("../testdata/creds_vector.txt");
        assert_eq!(
            decode(blob),
            Some((4242, "ffeeddccbbaa99887766554433221100".to_string()))
        );
    }
}
