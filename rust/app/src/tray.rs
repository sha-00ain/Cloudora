//! Windows notification-area (tray) icon using the Win32 API directly (`windows-sys` only holds
//! bindings, no runtime code). A hidden message-only window lives on its own thread; clicks are
//! forwarded to the UI through the callback.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayEvent {
    Open,
    Quit,
}

#[cfg(windows)]
mod imp {
    use super::TrayEvent;
    use std::sync::OnceLock;
    use windows_sys::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, WPARAM};
    use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows_sys::Win32::UI::Shell::{
        Shell_NotifyIconW, NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE, NOTIFYICONDATAW,
    };
    use windows_sys::Win32::UI::WindowsAndMessaging::*;

    const WM_TRAY: u32 = WM_APP + 1;
    const ID_OPEN: usize = 1;
    const ID_QUIT: usize = 2;

    struct Ctx {
        cb: Box<dyn Fn(TrayEvent) + Send + Sync>,
        open: Vec<u16>,
        quit: Vec<u16>,
    }
    static CTX: OnceLock<Ctx> = OnceLock::new();

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(Some(0)).collect()
    }

    unsafe extern "system" fn wndproc(h: HWND, msg: u32, w: WPARAM, l: LPARAM) -> LRESULT {
        if msg == WM_TRAY {
            if let Some(ctx) = CTX.get() {
                match (l & 0xffff) as u32 {
                    WM_LBUTTONUP => (ctx.cb)(TrayEvent::Open),
                    WM_RBUTTONUP => {
                        let menu = CreatePopupMenu();
                        AppendMenuW(menu, MF_STRING, ID_OPEN, ctx.open.as_ptr());
                        AppendMenuW(menu, MF_STRING, ID_QUIT, ctx.quit.as_ptr());
                        let mut p = POINT { x: 0, y: 0 };
                        GetCursorPos(&mut p);
                        SetForegroundWindow(h);
                        let cmd = TrackPopupMenu(
                            menu,
                            TPM_RETURNCMD | TPM_NONOTIFY,
                            p.x,
                            p.y,
                            0,
                            h,
                            std::ptr::null(),
                        );
                        DestroyMenu(menu);
                        match cmd as usize {
                            ID_OPEN => (ctx.cb)(TrayEvent::Open),
                            ID_QUIT => (ctx.cb)(TrayEvent::Quit),
                            _ => {}
                        }
                    }
                    _ => {}
                }
            }
            return 0;
        }
        DefWindowProcW(h, msg, w, l)
    }

    pub fn start(
        tip: &str,
        open: &str,
        quit: &str,
        cb: impl Fn(TrayEvent) + Send + Sync + 'static,
    ) {
        let ctx = Ctx {
            cb: Box::new(cb),
            open: wide(open),
            quit: wide(quit),
        };
        if CTX.set(ctx).is_err() {
            return;
        }
        let tip = wide(tip);
        std::thread::spawn(move || unsafe {
            let hinst = GetModuleHandleW(std::ptr::null());
            let class = wide("CloudoraTray");
            let mut wc: WNDCLASSW = std::mem::zeroed();
            wc.lpfnWndProc = Some(wndproc);
            wc.hInstance = hinst;
            wc.lpszClassName = class.as_ptr();
            RegisterClassW(&wc);
            let hwnd = CreateWindowExW(
                0,
                class.as_ptr(),
                class.as_ptr(),
                0,
                0,
                0,
                0,
                0,
                HWND_MESSAGE,
                std::ptr::null_mut(),
                hinst,
                std::ptr::null(),
            );
            if hwnd.is_null() {
                return;
            }
            let mut nid: NOTIFYICONDATAW = std::mem::zeroed();
            nid.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
            nid.hWnd = hwnd;
            nid.uID = 1;
            nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
            nid.uCallbackMessage = WM_TRAY;
            nid.hIcon = LoadIconW(std::ptr::null_mut(), IDI_APPLICATION);
            for (i, c) in tip.iter().take(127).enumerate() {
                nid.szTip[i] = *c;
            }
            Shell_NotifyIconW(NIM_ADD, &nid);
            let mut msg: MSG = std::mem::zeroed();
            while GetMessageW(&mut msg, std::ptr::null_mut(), 0, 0) > 0 {
                TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            Shell_NotifyIconW(NIM_DELETE, &nid);
        });
    }
}

/// Adds the tray icon (Windows only; elsewhere this does nothing).
pub fn start(tip: &str, open: &str, quit: &str, cb: impl Fn(TrayEvent) + Send + Sync + 'static) {
    #[cfg(windows)]
    imp::start(tip, open, quit, cb);
    #[cfg(not(windows))]
    {
        let _ = (tip, open, quit, cb);
    }
}
