//! Small QR code encoder (byte mode, error correction L, versions 1-10),
//! enough for Telegram's `tg://login?token=...` link (about 60 bytes).
//!
//! Verified by unit tests against published reference values (Reed-Solomon
//! codewords, format and version information words) and structural checks.
//! It has not been scanned with a camera: test with a phone before relying on it.

pub struct QrCode {
    pub size: usize,
    modules: Vec<bool>,
}

impl QrCode {
    pub fn dark(&self, x: usize, y: usize) -> bool {
        self.modules[y * self.size + x]
    }

    /// RGBA pixels with a quiet zone of `border` modules; `scale` pixels per module.
    pub fn to_rgba(
        &self,
        scale: usize,
        border: usize,
        dark: [u8; 4],
        light: [u8; 4],
    ) -> (u32, u32, Vec<u8>) {
        let side = (self.size + 2 * border) * scale;
        let mut px = Vec::with_capacity(side * side * 4);
        for y in 0..side {
            for x in 0..side {
                let (mx, my) = (x / scale, y / scale);
                let on = mx >= border
                    && my >= border
                    && mx - border < self.size
                    && my - border < self.size
                    && self.dark(mx - border, my - border);
                px.extend_from_slice(if on { &dark } else { &light });
            }
        }
        (side as u32, side as u32, px)
    }
}

// (data codewords, EC codewords per block, blocks in group 1, data per block in group 1,
//  blocks in group 2, data per block in group 2) for level L.
const BLOCKS: [(usize, usize, usize, usize, usize, usize); 10] = [
    (19, 7, 1, 19, 0, 0),
    (34, 10, 1, 34, 0, 0),
    (55, 15, 1, 55, 0, 0),
    (80, 20, 1, 80, 0, 0),
    (108, 26, 1, 108, 0, 0),
    (136, 18, 2, 68, 0, 0),
    (156, 20, 2, 78, 0, 0),
    (194, 24, 2, 97, 0, 0),
    (232, 30, 2, 116, 0, 0),
    (274, 18, 2, 68, 2, 69),
];

const ALIGN: [&[usize]; 10] = [
    &[],
    &[6, 18],
    &[6, 22],
    &[6, 26],
    &[6, 30],
    &[6, 34],
    &[6, 22, 38],
    &[6, 24, 42],
    &[6, 26, 46],
    &[6, 28, 50],
];

/// Maximum payload bytes for version 1..=10 at level L.
pub fn capacity_bytes(version: usize) -> usize {
    let data = BLOCKS[version - 1].0;
    let count_bits = if version < 10 { 8 } else { 16 };
    (data * 8 - 4 - count_bits) / 8
}

pub fn encode_text(text: &str) -> Option<QrCode> {
    let bytes = text.as_bytes();
    let version = (1..=10).find(|&v| bytes.len() <= capacity_bytes(v))?;
    let (data_cw, ec_len, g1n, g1d, g2n, g2d) = BLOCKS[version - 1];

    // Bit stream: mode 0100, count, bytes, terminator, padding.
    let mut bits: Vec<bool> = Vec::new();
    push_bits(&mut bits, 0b0100, 4);
    push_bits(
        &mut bits,
        bytes.len() as u32,
        if version < 10 { 8 } else { 16 },
    );
    for &b in bytes {
        push_bits(&mut bits, b as u32, 8);
    }
    let cap = data_cw * 8;
    let term = (cap - bits.len()).min(4);
    push_bits(&mut bits, 0, term);
    while !bits.len().is_multiple_of(8) {
        bits.push(false);
    }
    let mut data: Vec<u8> = bits
        .chunks(8)
        .map(|c| c.iter().fold(0u8, |a, &b| a << 1 | b as u8))
        .collect();
    let mut pad = [0xEC, 0x11].iter().cycle();
    while data.len() < data_cw {
        data.push(*pad.next().unwrap());
    }

    // Split into blocks, add EC, interleave.
    let mut blocks: Vec<(Vec<u8>, Vec<u8>)> = Vec::new();
    let mut at = 0;
    for _ in 0..g1n {
        let d = data[at..at + g1d].to_vec();
        at += g1d;
        let e = rs_remainder(&d, ec_len);
        blocks.push((d, e));
    }
    for _ in 0..g2n {
        let d = data[at..at + g2d].to_vec();
        at += g2d;
        let e = rs_remainder(&d, ec_len);
        blocks.push((d, e));
    }
    let mut stream: Vec<u8> = Vec::new();
    let max_d = g1d.max(g2d);
    for i in 0..max_d {
        for (d, _) in &blocks {
            if let Some(&b) = d.get(i) {
                stream.push(b);
            }
        }
    }
    for i in 0..ec_len {
        for (_, e) in &blocks {
            stream.push(e[i]);
        }
    }

    let size = 17 + 4 * version;
    let mut m = Matrix::new(size, version);
    m.draw_function_patterns();
    m.place_data(&stream);
    let mut best: Option<(u32, Matrix)> = None;
    for mask in 0..8 {
        let mut t = m.clone();
        t.apply_mask(mask);
        t.draw_format(mask);
        let p = t.penalty();
        if best.as_ref().is_none_or(|(bp, _)| p < *bp) {
            best = Some((p, t));
        }
    }
    let (_, fin) = best?;
    Some(QrCode {
        size,
        modules: fin.dark,
    })
}

fn push_bits(v: &mut Vec<bool>, val: u32, n: usize) {
    for i in (0..n).rev() {
        v.push(val >> i & 1 == 1);
    }
}

// ---- Reed-Solomon over GF(256), polynomial 0x11D ---------------------------

fn gf_mul(a: u8, b: u8) -> u8 {
    let (mut r, mut a, mut b) = (0u16, a as u16, b);
    while b != 0 {
        if b & 1 == 1 {
            r ^= a;
        }
        a <<= 1;
        if a & 0x100 != 0 {
            a ^= 0x11D;
        }
        b >>= 1;
    }
    r as u8
}

pub(crate) fn rs_remainder(data: &[u8], degree: usize) -> Vec<u8> {
    // Generator polynomial (x - a^0)(x - a^1)...(x - a^(degree-1)).
    let mut gen = vec![0u8; degree];
    gen[degree - 1] = 1;
    let mut root = 1u8;
    for _ in 0..degree {
        for j in 0..degree {
            gen[j] = gf_mul(gen[j], root);
            if j + 1 < degree {
                gen[j] ^= gen[j + 1];
            }
        }
        root = gf_mul(root, 2);
    }
    let mut rem = vec![0u8; degree];
    for &b in data {
        let factor = b ^ rem.remove(0);
        rem.push(0);
        for (r, g) in rem.iter_mut().zip(&gen) {
            *r ^= gf_mul(*g, factor);
        }
    }
    rem
}

// ---- Matrix -----------------------------------------------------------------

#[derive(Clone)]
struct Matrix {
    size: usize,
    version: usize,
    dark: Vec<bool>,
    func: Vec<bool>,
}

pub(crate) fn format_bits(mask: u32) -> u32 {
    // ECC level L = 01.
    let data = (1u32 << 3) | mask;
    let mut rem = data;
    for _ in 0..10 {
        rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    }
    (data << 10 | rem) ^ 0x5412
}

pub(crate) fn version_bits(version: u32) -> u32 {
    let mut rem = version;
    for _ in 0..12 {
        rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
    }
    version << 12 | rem
}

impl Matrix {
    fn new(size: usize, version: usize) -> Matrix {
        Matrix {
            size,
            version,
            dark: vec![false; size * size],
            func: vec![false; size * size],
        }
    }

    fn set(&mut self, x: usize, y: usize, v: bool) {
        self.dark[y * self.size + x] = v;
        self.func[y * self.size + x] = true;
    }

    fn draw_function_patterns(&mut self) {
        let n = self.size;
        for i in 0..n {
            self.set(6, i, i % 2 == 0);
            self.set(i, 6, i % 2 == 0);
        }
        for (cx, cy) in [(3, 3), (n - 4, 3), (3, n - 4)] {
            for dy in -4i32..=4 {
                for dx in -4i32..=4 {
                    let (x, y) = (cx as i32 + dx, cy as i32 + dy);
                    if x < 0 || y < 0 || x >= n as i32 || y >= n as i32 {
                        continue;
                    }
                    let d = dx.abs().max(dy.abs());
                    self.set(x as usize, y as usize, d != 2 && d != 4);
                }
            }
        }
        let pos = ALIGN[self.version - 1];
        for (i, &cy) in pos.iter().enumerate() {
            for (j, &cx) in pos.iter().enumerate() {
                let last = pos.len() - 1;
                if (i == 0 && j == 0) || (i == 0 && j == last) || (i == last && j == 0) {
                    continue;
                }
                for dy in -2i32..=2 {
                    for dx in -2i32..=2 {
                        let d = dx.abs().max(dy.abs());
                        self.set((cx as i32 + dx) as usize, (cy as i32 + dy) as usize, d != 1);
                    }
                }
            }
        }
        self.draw_format(0); // reserve the area
        if self.version >= 7 {
            let bits = version_bits(self.version as u32);
            for i in 0..18 {
                let b = bits >> i & 1 == 1;
                let (a, c) = (i / 3, n - 11 + i % 3);
                self.set(a, c, b);
                self.set(c, a, b);
            }
        }
    }

    fn draw_format(&mut self, mask: u32) {
        let bits = format_bits(mask);
        let n = self.size;
        let bit = |i: usize| bits >> i & 1 == 1;
        for i in 0..6 {
            self.set(8, i, bit(i));
        }
        self.set(8, 7, bit(6));
        self.set(8, 8, bit(7));
        self.set(7, 8, bit(8));
        for i in 9..15 {
            self.set(14 - i, 8, bit(i));
        }
        for i in 0..8 {
            self.set(n - 1 - i, 8, bit(i));
        }
        for i in 8..15 {
            self.set(8, n - 15 + i, bit(i));
        }
        self.set(8, n - 8, true); // always-dark module
    }

    fn place_data(&mut self, stream: &[u8]) {
        let n = self.size;
        let mut i = 0usize;
        let mut right = n as i32 - 1;
        while right >= 1 {
            if right == 6 {
                right = 5;
            }
            for vert in 0..n {
                for j in 0..2 {
                    let x = (right - j) as usize;
                    let upward = (right + 1) & 2 == 0;
                    let y = if upward { n - 1 - vert } else { vert };
                    if !self.func[y * n + x] && i < stream.len() * 8 {
                        self.dark[y * n + x] = stream[i / 8] >> (7 - i % 8) & 1 == 1;
                        i += 1;
                    }
                }
            }
            right -= 2;
        }
        debug_assert_eq!(i, stream.len() * 8, "all codeword bits must fit");
    }

    fn apply_mask(&mut self, mask: u32) {
        for y in 0..self.size {
            for x in 0..self.size {
                if self.func[y * self.size + x] {
                    continue;
                }
                let (xi, yi) = (x as u32, y as u32);
                let flip = match mask {
                    0 => (xi + yi) % 2 == 0,
                    1 => yi % 2 == 0,
                    2 => xi % 3 == 0,
                    3 => (xi + yi) % 3 == 0,
                    4 => (xi / 3 + yi / 2) % 2 == 0,
                    5 => xi * yi % 2 + xi * yi % 3 == 0,
                    6 => (xi * yi % 2 + xi * yi % 3) % 2 == 0,
                    _ => ((xi + yi) % 2 + xi * yi % 3) % 2 == 0,
                };
                if flip {
                    self.dark[y * self.size + x] ^= true;
                }
            }
        }
    }

    fn penalty(&self) -> u32 {
        let n = self.size;
        let at = |x: usize, y: usize| self.dark[y * n + x];
        let mut p = 0u32;
        // Rule 1: runs of 5+ same-colour modules; rule 3: finder-like 1:1:3:1:1 patterns.
        for horizontal in [true, false] {
            for a in 0..n {
                let line: Vec<bool> = (0..n)
                    .map(|b| if horizontal { at(b, a) } else { at(a, b) })
                    .collect();
                let mut run = 1;
                for i in 1..n {
                    if line[i] == line[i - 1] {
                        run += 1;
                    } else {
                        if run >= 5 {
                            p += 3 + (run - 5);
                        }
                        run = 1;
                    }
                }
                if run >= 5 {
                    p += 3 + (run - 5);
                }
                let pat = [true, false, true, true, true, false, true];
                for i in 0..n.saturating_sub(6) {
                    if line[i..i + 7] == pat {
                        let before = i >= 4 && line[i - 4..i].iter().all(|&b| !b);
                        let after = i + 11 <= n && line[i + 7..i + 11].iter().all(|&b| !b);
                        if before || after {
                            p += 40;
                        }
                    }
                }
            }
        }
        // Rule 2: 2x2 blocks.
        for y in 0..n - 1 {
            for x in 0..n - 1 {
                let c = at(x, y);
                if c == at(x + 1, y) && c == at(x, y + 1) && c == at(x + 1, y + 1) {
                    p += 3;
                }
            }
        }
        // Rule 4: dark/light balance.
        let dark = self.dark.iter().filter(|&&d| d).count();
        let pct = dark * 100 / (n * n);
        p += (pct.abs_diff(50) / 5) as u32 * 10;
        p
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reed_solomon_matches_published_example() {
        // "HELLO WORLD" 1-M worked example (Thonky / ISO 18004): 10 EC codewords.
        let data = [
            32, 91, 11, 120, 209, 114, 220, 77, 67, 64, 236, 17, 236, 17, 236, 17,
        ];
        assert_eq!(
            rs_remainder(&data, 10),
            vec![196, 35, 39, 119, 235, 215, 231, 226, 93, 23]
        );
    }

    #[test]
    fn format_and_version_words_match_spec_tables() {
        assert_eq!(format_bits(0), 0b111011111000100); // ECC L, mask 0
        assert_eq!(format_bits(1), 0b111001011110011); // ECC L, mask 1
        assert_eq!(version_bits(7), 0b000111110010010100);
        assert_eq!(version_bits(10), 0b001010010011010011);
    }

    #[test]
    fn capacities_match_spec() {
        assert_eq!(capacity_bytes(1), 17);
        assert_eq!(capacity_bytes(2), 32);
        assert_eq!(capacity_bytes(3), 53);
        assert_eq!(capacity_bytes(4), 78);
        assert_eq!(capacity_bytes(9), 230);
        assert_eq!(capacity_bytes(10), 271);
    }

    #[test]
    fn structure_is_valid() {
        let link = "tg://login?token=AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-AbCdE";
        let q = encode_text(link).unwrap();
        assert_eq!(q.size, 33); // version 4
                                // finder patterns
        for (ox, oy) in [(0, 0), (q.size - 7, 0), (0, q.size - 7)] {
            for d in 0..7 {
                assert!(
                    q.dark(ox + d, oy)
                        && q.dark(ox + d, oy + 6)
                        && q.dark(ox, oy + d)
                        && q.dark(ox + 6, oy + d)
                );
            }
            assert!(q.dark(ox + 3, oy + 3) && !q.dark(ox + 1, oy + 1));
        }
        // timing pattern and dark module
        for i in 8..q.size - 8 {
            assert_eq!(q.dark(i, 6), i % 2 == 0);
            assert_eq!(q.dark(6, i), i % 2 == 0);
        }
        assert!(q.dark(8, q.size - 8));
    }

    #[test]
    fn every_supported_version_encodes_and_oversize_is_rejected() {
        for v in 1..=10 {
            let text = "a".repeat(capacity_bytes(v));
            let q = encode_text(&text).unwrap_or_else(|| panic!("v{v}"));
            assert_eq!(q.size, 17 + 4 * v);
        }
        assert!(encode_text(&"a".repeat(capacity_bytes(10) + 1)).is_none());
    }

    #[test]
    fn rgba_has_quiet_zone() {
        let q = encode_text("hi").unwrap();
        let (w, h, px) = q.to_rgba(2, 4, [0, 0, 0, 255], [255, 255, 255, 255]);
        assert_eq!(w, h);
        assert_eq!(px.len(), (w * h * 4) as usize);
        assert_eq!(&px[0..4], &[255, 255, 255, 255]);
    }
}
