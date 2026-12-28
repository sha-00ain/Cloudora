//! UI strings in English and Bangla. One table, so a missing translation is a
//! compile error and the tests can check every key in both languages.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Lang {
    En,
    Bn,
}

impl Lang {
    pub fn code(self) -> &'static str {
        match self {
            Lang::En => "en",
            Lang::Bn => "bn",
        }
    }
    pub fn from_code(c: &str) -> Lang {
        if c.starts_with("bn") {
            Lang::Bn
        } else {
            Lang::En
        }
    }
    /// Language of the OS (Windows/Linux locale env), English if unknown.
    pub fn system() -> Lang {
        for k in ["LC_ALL", "LC_MESSAGES", "LANG"] {
            if let Ok(v) = std::env::var(k) {
                if !v.is_empty() {
                    return Lang::from_code(&v.to_lowercase());
                }
            }
        }
        Lang::En
    }
}

macro_rules! keys {
    ($($k:ident => ($en:expr, $bn:expr)),* $(,)?) => {
        #[derive(Debug, Clone, Copy, PartialEq, Eq)]
        #[allow(non_camel_case_types)]
        pub enum Key { $($k),* }
        pub const ALL_KEYS: &[Key] = &[$(Key::$k),*];
        pub fn tr(lang: Lang, key: Key) -> &'static str {
            match (lang, key) {
                $((Lang::En, Key::$k) => $en, (Lang::Bn, Key::$k) => $bn,)*
            }
        }
    };
}

keys! {
    app_name => ("Cloudora", "Cloudora"),
    starting => ("Starting…", "শুরু হচ্ছে…"),
    phone_title => ("Your phone number", "আপনার ফোন নম্বর"),
    phone_sub => ("Enter it with the country code, for example +8801700000000.", "দেশের কোডসহ লিখুন, যেমন +8801700000000।"),
    next => ("Next", "পরের ধাপ"),
    code_title => ("Enter the code", "কোডটি লিখুন"),
    code_sub => ("We sent a code to {0} in Telegram or by SMS.", "{0} নম্বরে Telegram বা SMS-এ কোড পাঠানো হয়েছে।"),
    code_hint => ("Code", "কোড"),
    sign_in => ("Sign in", "সাইন ইন"),
    password_title => ("Two-step password", "দ্বি-ধাপ পাসওয়ার্ড"),
    password_hint => ("Password", "পাসওয়ার্ড"),
    hint_prefix => ("Hint: {0}", "ইঙ্গিত: {0}"),
    use_qr => ("Sign in with QR code", "QR কোড দিয়ে সাইন ইন"),
    use_phone => ("Sign in with phone number", "ফোন নম্বর দিয়ে সাইন ইন"),
    qr_title => ("Scan to sign in", "স্ক্যান করে সাইন ইন করুন"),
    qr_sub => ("On your phone: Telegram > Settings > Devices > Link Desktop Device, then scan this code.", "ফোনে: Telegram > Settings > Devices > Link Desktop Device খুলে এই কোড স্ক্যান করুন।"),
    no_account => ("This number has no Telegram account. Register in the official app first.", "এই নম্বরে Telegram অ্যাকাউন্ট নেই। আগে অফিসিয়াল অ্যাপে রেজিস্টার করুন।"),
    unsupported_login => ("This login method is not supported yet. Use the official Telegram app.", "এই লগইন পদ্ধতি এখনও সমর্থিত নয়। অফিসিয়াল Telegram অ্যাপ ব্যবহার করুন।"),
    chats => ("Chats", "চ্যাট"),
    search => ("Search", "খুঁজুন"),
    search_in_chat => ("Search in this chat", "এই চ্যাটে খুঁজুন"),
    nothing_found => ("Nothing found", "কিছু পাওয়া যায়নি"),
    no_chats => ("No chats yet", "এখনও কোনো চ্যাট নেই"),
    select_chat => ("Select a chat to start messaging", "মেসেজ করতে একটি চ্যাট বেছে নিন"),
    message => ("Message", "মেসেজ লিখুন"),
    send => ("Send", "পাঠান"),
    attach => ("Attach", "সংযুক্ত করুন"),
    attach_photo => ("Photo", "ছবি"),
    attach_file => ("File", "ফাইল"),
    open => ("Open", "খুলুন"),
    download => ("Download", "ডাউনলোড"),
    downloading => ("Downloading…", "ডাউনলোড হচ্ছে…"),
    back => ("Back", "পিছনে"),
    close => ("Close", "বন্ধ"),
    info => ("Info", "তথ্য"),
    settings => ("Settings", "সেটিংস"),
    log_out => ("Log out", "লগ আউট"),
    theme => ("Theme", "থিম"),
    language => ("Language", "ভাষা"),
    notifications => ("Notifications", "নোটিফিকেশন"),
    enter_to_send => ("Press Enter to send", "Enter চাপলে পাঠান"),
    online => ("online", "অনলাইন"),
    today => ("Today", "আজ"),
    yesterday => ("Yesterday", "গতকাল"),
    last_seen => ("last seen {0}", "সর্বশেষ দেখা {0}"),
    offline => ("last seen recently", "কিছুক্ষণ আগে দেখা গেছে"),
    members => ("{0} members", "{0} জন সদস্য"),
    subscribers => ("{0} subscribers", "{0} জন সাবস্ক্রাইবার"),
    bio => ("Bio", "বায়ো"),
    description => ("Description", "বিবরণ"),
    username => ("Username", "ইউজারনেম"),
    phone => ("Phone", "ফোন"),
    call_unavailable => ("Calls are not available in this build yet. Use the official Telegram app for calls.", "এই সংস্করণে কল এখনও নেই। কলের জন্য অফিসিয়াল Telegram অ্যাপ ব্যবহার করুন।"),
    voice_message => ("Voice message", "ভয়েস মেসেজ"),
    err_phone => ("That phone number is not valid.", "ফোন নম্বরটি সঠিক নয়।"),
    err_code => ("That code is wrong.", "কোডটি ভুল।"),
    err_expired => ("The code expired. Request a new one.", "কোডের মেয়াদ শেষ। নতুন কোড নিন।"),
    err_password => ("Wrong password.", "পাসওয়ার্ড ভুল।"),
    err_flood => ("Too many attempts. Try again later.", "অনেকবার চেষ্টা হয়েছে। পরে আবার চেষ্টা করুন।"),
    err_timeout => ("No answer from Telegram. Check your connection.", "Telegram সাড়া দিচ্ছে না। সংযোগ দেখুন।"),
    err_generic => ("Something went wrong. Please try again.", "কিছু ভুল হয়েছে। আবার চেষ্টা করুন।"),
    err_no_creds => ("This build has no Telegram API credentials. See docs/RUST_CLIENT.md.", "এই বিল্ডে Telegram API তথ্য নেই। docs/RUST_CLIENT.md দেখুন।"),
    err_no_tdlib => ("TDLib could not be loaded. Reinstall Cloudora.", "TDLib লোড করা যায়নি। Cloudora আবার ইনস্টল করুন।"),
}

/// Replaces `{0}` with `arg`.
pub fn tr1(lang: Lang, key: Key, arg: &str) -> String {
    tr(lang, key).replace("{0}", arg)
}

/// Maps `auth::describe_error` text (English) to the active language.
pub fn error_key(code: i64, message: &str) -> Key {
    match message {
        m if m.starts_with("PHONE_NUMBER_INVALID") => Key::err_phone,
        m if m.starts_with("PHONE_CODE_INVALID") => Key::err_code,
        m if m.starts_with("PHONE_CODE_EXPIRED") => Key::err_expired,
        m if m.starts_with("PASSWORD_HASH_INVALID") => Key::err_password,
        m if m.starts_with("FLOOD_WAIT") => Key::err_flood,
        _ if code == 429 => Key::err_flood,
        "timeout" => Key::err_timeout,
        _ => Key::err_generic,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_key_is_translated_and_placeholders_match() {
        for &k in ALL_KEYS {
            let (en, bn) = (tr(Lang::En, k), tr(Lang::Bn, k));
            assert!(!en.is_empty() && !bn.is_empty(), "{k:?}");
            assert_eq!(
                en.contains("{0}"),
                bn.contains("{0}"),
                "placeholder mismatch {k:?}"
            );
        }
        assert!(ALL_KEYS.len() > 50);
    }

    #[test]
    fn bangla_differs_from_english_for_ui_words() {
        assert_ne!(tr(Lang::En, Key::send), tr(Lang::Bn, Key::send));
        assert_eq!(tr1(Lang::Bn, Key::members, "12"), "12 জন সদস্য");
    }

    #[test]
    fn language_codes() {
        assert_eq!(Lang::from_code("bn_BD.UTF-8"), Lang::Bn);
        assert_eq!(Lang::from_code("en_US"), Lang::En);
        assert_eq!(Lang::from_code(Lang::Bn.code()), Lang::Bn);
    }

    #[test]
    fn errors_map() {
        assert_eq!(error_key(400, "PHONE_CODE_INVALID"), Key::err_code);
        assert_eq!(error_key(429, "x"), Key::err_flood);
        assert_eq!(error_key(408, "timeout"), Key::err_timeout);
    }
}
