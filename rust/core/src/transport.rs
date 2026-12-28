//! Raw access to TDLib's JSON interface (`td_create_client_id`, `td_send`,
//! `td_receive`, `td_execute`) without any third-party crate.
//!
//! The library is opened at run time (`LoadLibraryW` / `dlopen`), exactly like
//! the Flutter build does through `dart:ffi`, so the same `tdjson.dll` /
//! `libtdjson.so` from CI is reused.

use std::ffi::{c_char, c_double, c_int, c_void, CStr, CString};

/// Minimal interface the client needs; tests plug in a fake.
pub trait Transport: Send + Sync {
    /// Queues a JSON request for TDLib.
    fn send(&self, json: &str);
    /// Blocks up to `timeout_secs` for the next JSON update/response.
    fn receive(&self, timeout_secs: f64) -> Option<String>;
    /// Synchronous request (only a few TDLib methods support it).
    fn execute(&self, json: &str) -> Option<String>;
}

#[derive(Debug)]
pub enum LoadError {
    Open(String),
    Symbol(&'static str),
}

impl std::fmt::Display for LoadError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            LoadError::Open(p) => write!(f, "cannot load TDLib library '{p}'"),
            LoadError::Symbol(s) => write!(f, "TDLib library lacks symbol {s}"),
        }
    }
}

impl std::error::Error for LoadError {}

#[cfg(windows)]
mod sys {
    use super::*;
    #[link(name = "kernel32")]
    extern "system" {
        pub fn LoadLibraryW(name: *const u16) -> *mut c_void;
        pub fn GetProcAddress(module: *mut c_void, name: *const c_char) -> *mut c_void;
    }
    pub unsafe fn open(path: &str) -> *mut c_void {
        let wide: Vec<u16> = path.encode_utf16().chain(std::iter::once(0)).collect();
        LoadLibraryW(wide.as_ptr())
    }
    pub unsafe fn sym(h: *mut c_void, name: &CStr) -> *mut c_void {
        GetProcAddress(h, name.as_ptr())
    }
}

#[cfg(unix)]
mod sys {
    use super::*;
    #[link(name = "dl")]
    extern "C" {
        fn dlopen(name: *const c_char, flags: c_int) -> *mut c_void;
        fn dlsym(h: *mut c_void, name: *const c_char) -> *mut c_void;
    }
    const RTLD_NOW: c_int = 2;
    pub unsafe fn open(path: &str) -> *mut c_void {
        match CString::new(path) {
            Ok(c) => dlopen(c.as_ptr(), RTLD_NOW),
            Err(_) => std::ptr::null_mut(),
        }
    }
    pub unsafe fn sym(h: *mut c_void, name: &CStr) -> *mut c_void {
        dlsym(h, name.as_ptr())
    }
}

type CreateClientId = unsafe extern "C" fn() -> c_int;
type SendFn = unsafe extern "C" fn(c_int, *const c_char);
type Receive = unsafe extern "C" fn(c_double) -> *const c_char;
type Execute = unsafe extern "C" fn(*const c_char) -> *const c_char;

/// The real library. The handle is intentionally never closed: TDLib keeps
/// threads alive for the whole process lifetime.
pub struct TdJson {
    client_id: c_int,
    send: SendFn,
    receive: Receive,
    execute: Option<Execute>,
}

// The function pointers are plain C functions; TDLib documents td_send and
// td_execute as thread-safe, and td_receive is only called from one thread.
unsafe impl Sync for TdJson {}
unsafe impl Send for TdJson {}

impl TdJson {
    pub fn open(path: &str) -> Result<TdJson, LoadError> {
        unsafe {
            let h = sys::open(path);
            if h.is_null() {
                return Err(LoadError::Open(path.to_string()));
            }
            let find = |n: &'static str| -> Result<*mut c_void, LoadError> {
                let c = CString::new(n).expect("static name");
                let p = sys::sym(h, &c);
                if p.is_null() {
                    Err(LoadError::Symbol(n))
                } else {
                    Ok(p)
                }
            };
            let create: CreateClientId = std::mem::transmute(find("td_create_client_id")?);
            let send: SendFn = std::mem::transmute(find("td_send")?);
            let receive: Receive = std::mem::transmute(find("td_receive")?);
            let execute = find("td_execute")
                .ok()
                .map(|p| std::mem::transmute::<*mut c_void, Execute>(p));
            Ok(TdJson {
                client_id: create(),
                send,
                receive,
                execute,
            })
        }
    }
}

impl Transport for TdJson {
    fn send(&self, json: &str) {
        if let Ok(c) = CString::new(json) {
            // td_send copies the request before returning.
            unsafe { (self.send)(self.client_id, c.as_ptr()) }
        }
    }

    fn receive(&self, timeout_secs: f64) -> Option<String> {
        unsafe {
            let p = (self.receive)(timeout_secs);
            if p.is_null() {
                return None;
            }
            // Valid only until the next td_receive: copy right away.
            Some(CStr::from_ptr(p).to_string_lossy().into_owned())
        }
    }

    fn execute(&self, json: &str) -> Option<String> {
        let f = self.execute?;
        let c = CString::new(json).ok()?;
        unsafe {
            let p = f(c.as_ptr());
            if p.is_null() {
                None
            } else {
                Some(CStr::from_ptr(p).to_string_lossy().into_owned())
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn missing_library_is_an_error_not_a_crash() {
        assert!(matches!(
            TdJson::open("definitely-not-here-tdjson"),
            Err(LoadError::Open(_))
        ));
    }
}
