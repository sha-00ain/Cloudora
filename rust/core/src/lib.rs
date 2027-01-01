//! Cloudora core: everything that is not drawing pixels.
//! No third-party crates, so it stays tiny and fully testable on any host.

pub mod accounts;
pub mod applock;
pub mod auth;
pub mod client;
pub mod config;
pub mod creds;
pub mod emoji;
pub mod export;
pub mod i18n;
pub mod json;
pub mod model;
pub mod modules;
pub mod notify;
pub mod poll;
pub mod proxy;
pub mod qr;
pub mod session;
pub mod settings;
pub mod sha256;
pub mod text;
pub mod theme;
pub mod timefmt;
pub mod transport;
pub mod update;
pub mod view;
