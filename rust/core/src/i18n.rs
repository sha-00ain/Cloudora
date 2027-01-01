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
    reply => ("Reply", "উত্তর দিন"),
    edit => ("Edit", "সম্পাদনা"),
    delete => ("Delete", "মুছুন"),
    delete_confirm => ("Delete this message?", "এই মেসেজটি মুছবেন?"),
    delete_for_all => ("Also delete for everyone", "সবার জন্য মুছুন"),
    forward => ("Forward", "ফরওয়ার্ড"),
    forward_to => ("Forward to…", "যাকে ফরওয়ার্ড করবেন…"),
    forwarded => ("Forwarded", "ফরওয়ার্ড করা"),
    copy => ("Copy", "কপি"),
    edited => ("edited", "সম্পাদিত"),
    editing => ("Editing message", "মেসেজ সম্পাদনা চলছে"),
    cancel => ("Cancel", "বাতিল"),
    pin => ("Pin", "পিন করুন"),
    unpin => ("Unpin", "পিন সরান"),
    mute => ("Mute", "মিউট"),
    unmute => ("Unmute", "আনমিউট"),
    archive => ("Archive", "আর্কাইভ"),
    unarchive => ("Unarchive", "আর্কাইভ থেকে সরান"),
    archived_chats => ("Archived chats", "আর্কাইভ করা চ্যাট"),
    mark_unread => ("Mark as unread", "অপঠিত চিহ্নিত করুন"),
    new_chat => ("New chat", "নতুন চ্যাট"),
    no_contacts => ("No contacts", "কোনো কন্টাক্ট নেই"),
    my_profile => ("My profile", "আমার প্রোফাইল"),
    connecting => ("Connecting…", "সংযোগ হচ্ছে…"),
    waiting_network => ("Waiting for network…", "নেটওয়ার্কের অপেক্ষায়…"),
    updating => ("Updating…", "আপডেট হচ্ছে…"),
    privacy_security => ("Privacy and security", "প্রাইভেসি ও নিরাপত্তা"),
    last_seen_priv => ("Last seen and online", "শেষ দেখা ও অনলাইন"),
    photo_priv => ("Profile photo", "প্রোফাইল ছবি"),
    calls_priv => ("Calls", "কল"),
    forwards_priv => ("Link in forwarded messages", "ফরওয়ার্ড মেসেজে লিংক"),
    everybody => ("Everybody", "সবাই"),
    my_contacts => ("My contacts", "আমার কন্টাক্ট"),
    nobody => ("Nobody", "কেউ না"),
    sessions => ("Active sessions", "সক্রিয় ডিভাইস"),
    this_device => ("This device", "এই ডিভাইস"),
    end_session => ("End session", "সেশন শেষ করুন"),
    end_other_sessions => ("End all other sessions", "অন্য সব সেশন শেষ করুন"),
    blocked_users => ("Blocked users", "ব্লক করা ব্যবহারকারী"),
    unblock => ("Unblock", "আনব্লক"),
    no_blocked => ("No blocked users", "কেউ ব্লক করা নেই"),
    storage => ("Storage", "স্টোরেজ"),
    storage_used => ("Downloads {0}, database {1}", "ডাউনলোড {0}, ডাটাবেস {1}"),
    clear_cache => ("Clear downloaded files", "ডাউনলোড করা ফাইল মুছুন"),
    read_receipts => ("Mark messages as read when opened", "খুললে মেসেজ পঠিত চিহ্নিত করুন"),
    mark_read_now => ("Mark as read", "পঠিত চিহ্নিত করুন"),
    background_service => ("Keep running in background", "ব্যাকগ্রাউন্ডে চালু রাখুন"),
    background_note => ("Shows a permanent notification so messages arrive when the app is closed.", "অ্যাপ বন্ধ থাকলেও মেসেজ পেতে একটি স্থায়ী নোটিফিকেশন দেখায়।"),
    views => ("{0} views", "{0} বার দেখা"),
    poll => ("Poll", "পোল"),
    poll_votes => ("{0} votes", "{0} ভোট"),
    poll_closed => ("Final results", "চূড়ান্ত ফলাফল"),
    voice_play => ("Play", "চালান"),
    voice_record_hint => ("Hold to record", "ধরে রেখে রেকর্ড করুন"),
    mic_denied => ("Microphone permission denied", "মাইক্রোফোনের অনুমতি দেওয়া হয়নি"),
    saved_messages => ("Saved messages", "সেভ করা মেসেজ"),
    forward_no_author => ("Forward without author", "লেখকের নাম ছাড়া ফরওয়ার্ড"),
    all_chats => ("All chats", "সব চ্যাট"),
    send_silent => ("Send without sound", "শব্দ ছাড়া পাঠান"),
    font_size => ("Text size", "লেখার আকার"),
    compact_list => ("Compact chat list", "ছোট চ্যাট তালিকা"),
    pinned => ("Pinned message", "পিন করা মেসেজ"),
    translate => ("Translate", "অনুবাদ"),
    translation => ("Translation", "অনুবাদ"),
    remind_me => ("Remind me", "মনে করিয়ে দিন"),
    remind_10m => ("In 10 minutes", "১০ মিনিট পরে"),
    remind_1h => ("In 1 hour", "১ ঘণ্টা পরে"),
    remind_tomorrow => ("Tomorrow", "আগামীকাল"),
    reminder_set => ("Reminder saved in Saved messages", "রিমাইন্ডার সেভ করা মেসেজে রাখা হয়েছে"),
    message_info => ("Message info", "মেসেজের তথ্য"),
    open_link => ("Open link", "লিংক খুলুন"),
    members_list => ("Members", "সদস্য"),
    invite_link => ("Invite link", "ইনভাইট লিংক"),
    leave_chat => ("Leave", "ছেড়ে যান"),
    leave_confirm => ("Leave this chat?", "এই চ্যাট ছেড়ে যাবেন?"),
    auto_delete => ("Auto-delete messages", "মেসেজ নিজে মুছে যাক"),
    auto_off => ("Off", "বন্ধ"),
    auto_day => ("After 1 day", "১ দিন পরে"),
    auto_week => ("After 1 week", "১ সপ্তাহ পরে"),
    auto_month => ("After 1 month", "১ মাস পরে"),
    export_chat => ("Export chat", "চ্যাট এক্সপোর্ট"),
    export_html => ("Export as HTML", "HTML হিসেবে"),
    export_json => ("Export as JSON lines", "JSON হিসেবে"),
    more_settings => ("More settings", "আরও সেটিংস"),
    edit_name => ("Change my name", "আমার নাম বদলান"),
    edit_bio => ("Change my bio", "আমার বায়ো বদলান"),
    edit_username => ("Change my username", "ইউজারনেম বদলান"),
    add_contact => ("Add contact (phone, name)", "কন্টাক্ট যোগ (ফোন, নাম)"),
    create_group => ("Create group (name)", "গ্রুপ তৈরি (নাম)"),
    search_public => ("Search public chats", "পাবলিক চ্যাট খুঁজুন"),
    proxy => ("Proxy", "প্রক্সি"),
    proxy_hint => ("socks5://user:pass@host:port or mtproto://host:port/secret", "socks5://user:pass@host:port বা mtproto://host:port/secret"),
    proxy_off => ("Turn proxy off", "প্রক্সি বন্ধ করুন"),
    proxy_bad => ("Proxy format not understood", "প্রক্সির ফরম্যাট বোঝা যায়নি"),
    keep_deleted => ("Keep deleted messages (until closed)", "মুছে ফেলা মেসেজ রাখুন (অ্যাপ বন্ধ হওয়া পর্যন্ত)"),
    deleted_mark => ("deleted", "মুছে ফেলা"),
    mute_words => ("Mute words (comma separated)", "মিউট শব্দ (কমা দিয়ে)"),
    quick_replies => ("Quick replies", "দ্রুত উত্তর"),
    add_quick_reply => ("Add a quick reply", "দ্রুত উত্তর যোগ"),
    clear_quick_replies => ("Remove all quick replies", "সব দ্রুত উত্তর মুছুন"),
    autostart => ("Start with Windows", "Windows-এর সাথে চালু"),
    app_lock => ("App lock (PIN)", "অ্যাপ লক (PIN)"),
    set_pin => ("Set PIN (4-12 digits)", "PIN দিন (৪-১২ সংখ্যা)"),
    remove_pin => ("Remove PIN", "PIN সরান"),
    custom_accent => ("Custom accent colour (#RRGGBB, - to reset)", "নিজের অ্যাকসেন্ট রঙ (#RRGGBB, রিসেট: -)"),
    remove_member => ("Remove a member…", "সদস্য সরান…"),
    set_profile_photo => ("Set profile photo", "প্রোফাইল ছবি বদলান"),
    select_msgs => ("Select", "বাছাই করুন"),
    selected_n => ("{0} selected", "{0}টি বাছাই"),
    secret_chat => ("New secret chat", "নতুন সিক্রেট চ্যাট"),
    delete_selected => ("Delete selected ({0})", "বাছাইকৃত মুছুন ({0})"),
    forward_selected => ("Forward selected ({0})", "বাছাইকৃত ফরওয়ার্ড ({0})"),
    clear_selection => ("Clear selection", "বাছাই বাতিল"),
    unsupported_story => ("This story type is not supported", "এই স্টোরি দেখা যায় না"),
    stories => ("Stories", "স্টোরি"),
    modules => ("Add-ons", "অ্যাড-অন"),
    module_download => ("Download: {0}", "ডাউনলোড: {0}"),
    module_installed => ("Installed: {0}", "ইনস্টল করা: {0}"),
    module_busy => ("Downloading add-on…", "অ্যাড-অন ডাউনলোড হচ্ছে…"),
    module_failed => ("Add-on download failed", "অ্যাড-অন ডাউনলোড ব্যর্থ"),
    module_none => ("No add-ons are published yet", "এখনো কোনো অ্যাড-অন নেই"),
    voice_needs_module => ("Voice messages need the small voice add-on. Download it now?", "ভয়েস মেসেজের জন্য ছোট ভয়েস অ্যাড-অন লাগবে। এখন ডাউনলোড করবেন?"),
    recording => ("Recording… tap again to send", "রেকর্ড হচ্ছে… পাঠাতে আবার চাপুন"),
    accounts => ("Accounts", "অ্যাকাউন্ট"),
    add_account => ("Add account", "অ্যাকাউন্ট যোগ করুন"),
    remove_account => ("Remove an account…", "অ্যাকাউন্ট সরান…"),
    account_switch_note => ("The app restarts into the chosen account", "অ্যাপ বেছে নেওয়া অ্যাকাউন্টে আবার চালু হবে"),
    tray_open => ("Open Cloudora", "Cloudora খুলুন"),
    tray_quit => ("Quit", "বন্ধ করুন"),
    poll_create => ("New poll", "নতুন পোল"),
    poll_hint => ("Question | option | option   (* marks the right answer of a quiz)", "প্রশ্ন | অপশন | অপশন   (কুইজে সঠিকটির আগে *)"),
    poll_bad => ("A poll needs a question and 2–10 options", "পোলে প্রশ্ন ও ২–১০টি অপশন লাগবে"),
    copy_link => ("Copy message link", "মেসেজ লিংক কপি"),
    copied => ("Copied", "কপি হয়েছে"),
    delete_contact => ("Delete contact", "কন্টাক্ট মুছুন"),
    data_saver => ("Data saver (photos on tap)", "ডাটা সেভার (ছবি ট্যাপে)"),
    hide_stories => ("Hide stories bar", "স্টোরি বার লুকান"),
    start_hidden => ("Start in tray", "ট্রে-তে চালু হোক"),
    biometric => ("Unlock with fingerprint/face", "ফিঙ্গারপ্রিন্ট/ফেস দিয়ে আনলক"),
    mark_all_read => ("Mark all chats as read", "সব চ্যাট পড়া হিসেবে চিহ্নিত করুন"),
    two_step => ("Two-step password", "টু-স্টেপ পাসওয়ার্ড"),
    two_step_set => ("New password (leave current empty if none)", "নতুন পাসওয়ার্ড"),
    two_step_old => ("Current password (- if none)", "বর্তমান পাসওয়ার্ড"),
    two_step_remove => ("Remove two-step password", "টু-স্টেপ পাসওয়ার্ড সরান"),
    two_step_done => ("Password updated", "পাসওয়ার্ড আপডেট হয়েছে"),
    enter_pin => ("Enter PIN", "PIN দিন"),
    wrong_pin => ("Wrong PIN", "ভুল PIN"),
    bad_pin => ("PIN must be 4-12 digits", "PIN ৪-১২ সংখ্যার হতে হবে"),
    check_updates => ("Check for updates", "আপডেট দেখুন"),
    update_available => ("New version {0} is available", "নতুন ভার্সন {0} পাওয়া যাচ্ছে"),
    up_to_date => ("You have the latest version", "আপনার ভার্সন সর্বশেষ"),
    emoji => ("Emoji", "ইমোজি"),
    ok => ("OK", "ঠিক আছে"),
    done => ("Done", "হয়েছে"),
    not_found => ("Nothing found", "কিছু পাওয়া যায়নি"),
    saved_ok => ("Saved", "সংরক্ষিত"),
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
