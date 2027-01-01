//! Emoji for the picker: small fixed table, no font or image data.

pub const CATEGORIES: [(&str, &str); 6] = [
    ("😀", "😀😃😄😁😆😅😂🤣🥲😊😇🙂🙃😉😌😍🥰😘😗😙😚😋😛😝😜🤪🤨🧐🤓😎🥳😏😒😞😔😟😕🙁😣😖😫😩🥺😢😭😤😠😡🤬🤯😳🥵🥶😱😨😰😥😓🤗🤔🤭🤫🤥😶😐😑😬🙄😯😦😧😮😲🥱😴🤤😪😵🤐🥴🤢🤮🤧😷🤒🤕"),
    ("👍", "👍👎👌✌🤞🤟🤘🤙👈👉👆👇☝👏🙌👐🤲🤝🙏✍💪🦾👀👁👅👄💋"),
    ("❤", "❤🧡💛💚💙💜🖤🤍🤎💔❣💕💞💓💗💖💘💝💟☮✝☪🕉☸✡🔯☯☦⭐🌟✨⚡🔥💥💫🎉🎊🎈🎁🏆🥇"),
    ("🐶", "🐶🐱🐭🐹🐰🦊🐻🐼🐨🐯🦁🐮🐷🐸🐵🐔🐧🐦🐤🦆🦅🦉🦇🐺🐗🐴🦄🐝🐛🦋🐌🐞🐜🐢🐍🦎🐙🦑🦀🐠🐟🐬🐳🐋🦈🐊"),
    ("🍎", "🍎🍐🍊🍋🍌🍉🍇🍓🍈🍒🍑🥭🍍🥥🥝🍅🥑🍆🥔🥕🌽🌶🥒🥬🥦🍄🥜🍞🥐🥖🧀🍗🍖🍔🍟🍕🌭🌮🌯🍝🍜🍣🍰🎂🍩🍪🍫🍬🍭☕🍵🍺🍷"),
    ("⚽", "⚽🏀🏈⚾🎾🏐🏉🎱🏓🏸🥊🎯🎮🎲🎸🎹🎻🎧🎤🚗🚕🚌🚀✈🚲🏠🏝🌍🌙☀⛅🌈❄☔"),
];

/// Splits a category into display rows of `per_row` emoji (grapheme clusters kept simple:
/// variation selectors stay attached to the emoji before them).
pub fn rows(category: usize, per_row: usize) -> Vec<Vec<String>> {
    let Some((_, all)) = CATEGORIES.get(category) else {
        return Vec::new();
    };
    let mut items: Vec<String> = Vec::new();
    for c in all.chars() {
        if c == '\u{fe0f}' || c == '\u{200d}' {
            if let Some(last) = items.last_mut() {
                last.push(c);
            }
        } else {
            items.push(c.to_string());
        }
    }
    items.chunks(per_row.max(1)).map(|c| c.to_vec()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rows_are_even_and_complete() {
        for i in 0..CATEGORIES.len() {
            let r = rows(i, 8);
            assert!(!r.is_empty());
            assert!(r[..r.len() - 1].iter().all(|x| x.len() == 8));
            assert!(r.iter().flatten().all(|e| !e.is_empty()));
        }
        assert!(rows(99, 8).is_empty());
    }
}
