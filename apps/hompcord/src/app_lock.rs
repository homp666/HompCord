//! Optional Windows UI lock. Only an opt-in marker is stored, never a PIN.
use std::sync::{atomic::{AtomicBool, Ordering}, mpsc};
use std::time::Duration;
use windows::core::{factory, w, HSTRING};
use windows::Foundation::IAsyncOperation;
use windows::Security::Credentials::UI::{
    UserConsentVerifier, UserConsentVerifierAvailability, UserConsentVerificationResult,
};
use windows::Win32::Foundation::HWND;
use windows::Win32::System::WinRT::{IUserConsentVerifierInterop, RoInitialize, RoUninitialize, RO_INIT_MULTITHREADED};
use windows::Win32::UI::WindowsAndMessaging::*;

static ENABLED: AtomicBool = AtomicBool::new(false);
static WATCHING: AtomicBool = AtomicBool::new(false);
static CLOSING: AtomicBool = AtomicBool::new(false);

#[link(name="Wtsapi32")]
unsafe extern "system" {
    fn WTSRegisterSessionNotification(hwnd: isize, flags: u32) -> i32;
    fn WTSUnRegisterSessionNotification(hwnd: isize) -> i32;
}

pub fn watch(hwnd: isize) {
    WATCHING.store(unsafe { WTSRegisterSessionNotification(hwnd, 0) != 0 }, Ordering::Release);
}

pub fn unwatch(hwnd: isize) {
    if WATCHING.swap(false, Ordering::AcqRel) {
        unsafe { WTSUnRegisterSessionNotification(hwnd); }
    }
}

pub fn enabled() -> bool { ENABLED.load(Ordering::Acquire) }

pub fn session_ended() -> bool {
    if !enabled() { return false; }
    CLOSING.store(true, Ordering::Release);
    true
}

pub fn closing() -> bool { CLOSING.load(Ordering::Acquire) }

use crate::paths::app_lock_marker as marker;

fn verify(window: isize) -> windows::core::Result<bool> {
    if window == 0 { return Ok(false); }
    unsafe { RoInitialize(RO_INIT_MULTITHREADED)?; }
    let result = (|| {
        if UserConsentVerifier::CheckAvailabilityAsync()?.get()? != UserConsentVerifierAvailability::Available {
            return Ok(false);
        }
        let verifier = factory::<UserConsentVerifier, IUserConsentVerifierInterop>()?;
        let op: IAsyncOperation<UserConsentVerificationResult> = unsafe {
            verifier.RequestVerificationForWindowAsync(HWND(window as *mut _), &HSTRING::from("HompCord · Windows Hello"))?
        };
        Ok(verified(op.get()?))
    })();
    unsafe { RoUninitialize(); }
    result
}

fn verified(status: UserConsentVerificationResult) -> bool {
    status == UserConsentVerificationResult::Verified
}

fn request(window: isize) -> mpsc::Receiver<bool> {
    let (send, recv) = mpsc::channel();
    let _ = std::thread::Builder::new().name("hello".into()).spawn(move || {
        let _ = send.send(verify(window).unwrap_or(false));
    });
    recv
}

// Keep a real owner window pumping messages. No backend, account or cached chat
// is started before successful consent. Cancellation closes this launch.
pub fn startup() -> bool {
    let Some(path) = marker() else { return false };
    match path.try_exists() {
        Ok(false) => return true,
        Err(_) => return false,
        Ok(true) => ENABLED.store(true, Ordering::Release),
    }
    unsafe {
        let Ok(hwnd) = CreateWindowExW(
            WS_EX_APPWINDOW, w!("STATIC"), w!("HompCord   ·   Windows Hello"),
            WS_CAPTION | WS_SYSMENU | WS_VISIBLE, CW_USEDEFAULT, CW_USEDEFAULT, 368, 102,
            HWND::default(), HMENU::default(), None, None,
        ) else { return false };
        watch(hwnd.0 as isize);
        let result = request(hwnd.0 as isize);
        let success = 'pump: loop {
            let mut msg = MSG::default();
            while PeekMessageW(&mut msg, HWND::default(), 0, 0, PM_REMOVE).as_bool() {
                if msg.message == WM_QUIT || msg.message == WM_CLOSE
                    || (msg.message == WM_WTSSESSION_CHANGE && matches!(msg.wParam.0, 2 | 4 | 7)) {
                    break 'pump false;
                }
                let _ = TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            if !IsWindow(hwnd).as_bool() { break false; }
            match result.recv_timeout(Duration::from_millis(16)) {
                Ok(ok) => break ok,
                Err(mpsc::RecvTimeoutError::Disconnected) => break false,
                Err(mpsc::RecvTimeoutError::Timeout) => {}
            }
        };
        unwatch(hwnd.0 as isize);
        let _ = DestroyWindow(hwnd);
        success
    }
}

fn store_setting(on: bool) -> std::io::Result<()> {
    let path = marker().ok_or_else(|| std::io::Error::other("No preferences directory"))?;
    if on {
        std::fs::create_dir_all(path.parent().unwrap())?;
        std::fs::write(&path, b"1")?;
    } else {
        std::fs::remove_file(path)?;
    }
    ENABLED.store(on, Ordering::Release);
    crate::tray::clear_notifications();
    Ok(())
}

#[derive(Default)]
pub struct Lock {
    pending: Option<(bool, mpsc::Receiver<bool>)>,
    failed: bool,
}

impl Lock {
    pub fn poll(&mut self, ctx: &eframe::egui::Context) {
        let Some((target, rx)) = &self.pending else { return };
        match rx.try_recv() {
            Err(mpsc::TryRecvError::Empty) => {
                ctx.request_repaint_after(Duration::from_millis(100));
                return;
            }
            Ok(true) if !closing() => self.failed = store_setting(*target).is_err(),
            _ => self.failed = true,
        }
        self.pending = None;
    }

    pub fn panel(&mut self, ui: &mut eframe::egui::Ui, window: isize, demo: bool) -> bool {
        use crate::i18n::tr;
        use eframe::egui::{Button, RichText};
        let mut lock = false;
        ui.group(|ui| {
            ui.set_width(ui.available_width());
            ui.label(RichText::new("App Lock   ·   Windows Hello").size(19.0).strong());
            ui.label(tr("Verify at startup and hide notification previews. Locking closes HompCord, including calls. Reopen to unlock."));
            if demo {
                ui.label(tr("Available outside the demo on Windows 11 with Windows Hello configured."));
                return;
            }
            ui.label(tr("Requires Windows 11 with Windows Hello set up. Local files are not encrypted."));
            let on = enabled();
            let ready = window != 0 && self.pending.is_none() && (WATCHING.load(Ordering::Acquire) || on);
            ui.horizontal_wrapped(|ui| {
                let label = if on { "Disable App Lock" } else { "Enable App Lock" };
                if ui.add_enabled(ready, Button::new(tr(label))).clicked() {
                    self.failed = false;
                    self.pending = Some((!on, request(window)));
                    ui.ctx().request_repaint();
                }
                if self.pending.is_some() { ui.spinner(); }
                if on && ui.button(tr("Lock now")).clicked() {
                    lock = session_ended();
                }
            });
            if !WATCHING.load(Ordering::Acquire) { ui.label(tr("Windows session monitoring is unavailable.")); }
            if self.failed {
                ui.label(tr("Verification or saving failed. Check Windows Hello and try again."));
            }
        });
        ui.add_space(16.0);
        lock
    }
}

#[test]
fn only_verified_consent_opens_the_client() {
    assert!(!startup());
    assert!(verified(UserConsentVerificationResult::Verified));
    for state in 1..=8 {
        assert!(!verified(UserConsentVerificationResult(state)));
    }
}
