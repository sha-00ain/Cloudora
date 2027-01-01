//! Optional app lock (PIN). Stores only a salted, stretched hash; the PIN never leaves the device.

use crate::sha256::{hex, sha256};

const ROUNDS: u32 = 20_000;

fn stretch(salt: &str, pin: &str) -> String {
    let mut h = sha256(format!("{salt}:{pin}").as_bytes());
    for _ in 0..ROUNDS {
        let mut buf = h.to_vec();
        buf.extend_from_slice(salt.as_bytes());
        h = sha256(&buf);
    }
    hex(&h)
}

/// `salt` should be random (the app passes 16 random bytes as hex).
pub fn make_hash(salt: &str, pin: &str) -> String {
    stretch(salt, pin)
}

pub fn verify(salt: &str, hash: &str, pin: &str) -> bool {
    if salt.is_empty() || hash.is_empty() {
        return false;
    }
    let a = stretch(salt, pin);
    // Constant-time compare.
    a.len() == hash.len()
        && a.bytes()
            .zip(hash.bytes())
            .fold(0u8, |d, (x, y)| d | (x ^ y))
            == 0
}

/// 4 to 12 digits.
pub fn valid_pin(pin: &str) -> bool {
    (4..=12).contains(&pin.len()) && pin.bytes().all(|b| b.is_ascii_digit())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pin_round_trip() {
        let h = make_hash("0a1b2c", "2468");
        assert!(verify("0a1b2c", &h, "2468"));
        assert!(!verify("0a1b2c", &h, "2469"));
        assert!(!verify("other", &h, "2468"), "salt matters");
        assert!(!verify("", "", ""), "no lock set never verifies");
        assert!(!h.contains("2468"));
    }

    #[test]
    fn pin_rules() {
        assert!(valid_pin("1234") && valid_pin("123456789012"));
        assert!(!valid_pin("123") && !valid_pin("12a4") && !valid_pin("1234567890123"));
    }
}
