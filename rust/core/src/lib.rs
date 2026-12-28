//! Cloudora core: everything that is not drawing pixels.
//! No third-party crates, so it stays tiny and fully testable on any host.

pub mod auth;
pub mod client;
pub mod config;
pub mod i18n;
pub mod json;
pub mod model;
pub mod notify;
pub mod qr;
pub mod session;
pub mod settings;
pub mod theme;
pub mod timefmt;
pub mod transport;
pub mod view;
