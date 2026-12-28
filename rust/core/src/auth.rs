//! Login state machine, driven by `updateAuthorizationState`.

use crate::json::Json;

#[derive(Debug, Clone, PartialEq)]
pub enum AuthState {
    WaitParameters,
    WaitPhone,
    WaitCode {
        phone: String,
    },
    WaitPassword {
        hint: String,
    },
    WaitRegistration,
    /// Waiting for another device to scan the QR link.
    WaitQr {
        link: String,
    },
    Ready,
    LoggingOut,
    Closing,
    Closed,
    Other(String),
}

impl AuthState {
    /// Accepts the `authorizationState*` object itself.
    pub fn parse(state: &Json) -> AuthState {
        match state.kind() {
            "authorizationStateWaitTdlibParameters" => AuthState::WaitParameters,
            "authorizationStateWaitPhoneNumber" => AuthState::WaitPhone,
            "authorizationStateWaitCode" => AuthState::WaitCode {
                phone: state
                    .get("code_info")
                    .get("phone_number")
                    .str_or("")
                    .to_string(),
            },
            "authorizationStateWaitPassword" => AuthState::WaitPassword {
                hint: state.get("password_hint").str_or("").to_string(),
            },
            "authorizationStateWaitRegistration" => AuthState::WaitRegistration,
            "authorizationStateWaitOtherDeviceConfirmation" => AuthState::WaitQr {
                link: state.get("link").str_or("").to_string(),
            },
            "authorizationStateReady" => AuthState::Ready,
            "authorizationStateLoggingOut" => AuthState::LoggingOut,
            "authorizationStateClosing" => AuthState::Closing,
            "authorizationStateClosed" => AuthState::Closed,
            other => AuthState::Other(other.to_string()),
        }
    }
}

pub fn phone_request(phone: &str) -> Json {
    Json::obj([
        ("@type", "setAuthenticationPhoneNumber".into()),
        ("phone_number", phone.trim().into()),
    ])
}

pub fn code_request(code: &str) -> Json {
    Json::obj([
        ("@type", "checkAuthenticationCode".into()),
        ("code", code.trim().into()),
    ])
}

pub fn password_request(password: &str) -> Json {
    Json::obj([
        ("@type", "checkAuthenticationPassword".into()),
        ("password", password.into()),
    ])
}

pub fn qr_request() -> Json {
    Json::obj([
        ("@type", "requestQrCodeAuthentication".into()),
        ("other_user_ids", Json::Arr(vec![])),
    ])
}

pub fn log_out_request() -> Json {
    Json::obj([("@type", "logOut".into())])
}

/// Friendly text for the errors a login screen can show.
pub fn describe_error(code: i64, message: &str) -> &'static str {
    match message {
        m if m.starts_with("PHONE_NUMBER_INVALID") => "That phone number is not valid.",
        m if m.starts_with("PHONE_CODE_INVALID") => "That code is wrong.",
        m if m.starts_with("PHONE_CODE_EXPIRED") => "The code expired. Request a new one.",
        m if m.starts_with("PASSWORD_HASH_INVALID") => "Wrong password.",
        m if m.starts_with("FLOOD_WAIT") || code == 429 => "Too many attempts. Try again later.",
        "timeout" => "No answer from Telegram. Check your connection.",
        _ => "Something went wrong. Please try again.",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_states() {
        let s = Json::parse(
            r#"{"@type":"authorizationStateWaitCode","code_info":{"phone_number":"+88017"}}"#,
        )
        .unwrap();
        assert_eq!(
            AuthState::parse(&s),
            AuthState::WaitCode {
                phone: "+88017".into()
            }
        );
        let r = Json::parse(r#"{"@type":"authorizationStateReady"}"#).unwrap();
        assert_eq!(AuthState::parse(&r), AuthState::Ready);
        let q = Json::parse(
            r#"{"@type":"authorizationStateWaitOtherDeviceConfirmation","link":"tg://login?token=x"}"#,
        )
        .unwrap();
        assert_eq!(
            AuthState::parse(&q),
            AuthState::WaitQr {
                link: "tg://login?token=x".into()
            }
        );
        let x = Json::parse(r#"{"@type":"authorizationStateWaitEmailAddress"}"#).unwrap();
        assert!(matches!(AuthState::parse(&x), AuthState::Other(_)));
    }

    #[test]
    fn requests_trim_input() {
        assert_eq!(
            phone_request(" +1 ").get("phone_number").as_str(),
            Some("+1")
        );
        assert_eq!(code_request("12345 ").get("code").as_str(), Some("12345"));
    }

    #[test]
    fn errors_are_friendly() {
        assert_eq!(
            describe_error(400, "PHONE_CODE_INVALID"),
            "That code is wrong."
        );
        assert_eq!(
            describe_error(429, "Too Many Requests: retry after 5"),
            "Too many attempts. Try again later."
        );
    }
}
