//! What HompCord needs on Linux that Windows does by itself.
//!
//! The embedded web pages (Discord's login page, captchas, media players) are
//! WebKitGTK views. wry places them inside HompCord's window through X11, so
//! HompCord runs as an X11 window (XWayland on a Wayland desktop), and GTK has
//! to be started on the UI thread and given its events every frame.

use std::ffi::{OsStr, OsString};
use std::io::{Read, Write};
use std::os::fd::AsRawFd;
use std::os::linux::net::SocketAddrExt;
use std::os::unix::net::{SocketAddr, UnixListener, UnixStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::OnceLock;
use std::time::{Duration, Instant};

static GTK_READY: AtomicBool = AtomicBool::new(false);

static FORCED_X11: AtomicBool = AtomicBool::new(false);

/// The variables `prefer_x11` changed, with the values they had before (`None`:
/// not set). The programs HompCord starts get these back: a browser opened
/// from a link would otherwise inherit GDK_BACKEND=x11 and no WAYLAND_DISPLAY,
/// and run under XWayland too.
static DESKTOP_ENV: OnceLock<Vec<(&'static str, Option<OsString>)>> = OnceLock::new();

/// First thing in `main`, before any other thread exists (changing the
/// environment isn't safe once one does): winit and GTK pick Wayland when they
/// can, and the child web views need X11.
pub fn prefer_x11() {
    let mut changed = Vec::new();
    // WebKitGTK's DMA-BUF renderer fails inside an X11 window on some setups
    // (NVIDIA under XWayland: GLXBadWindow as the login page opens, issue
    // #15); its older renderer draws the pages fine. A value the person set
    // themselves is kept.
    if std::env::var_os("WEBKIT_DISABLE_DMABUF_RENDERER").is_none() {
        std::env::set_var("WEBKIT_DISABLE_DMABUF_RENDERER", "1");
        changed.push(("WEBKIT_DISABLE_DMABUF_RENDERER", None));
    }
    if let (Some(wayland), Some(_)) = (std::env::var_os("WAYLAND_DISPLAY"), std::env::var_os("DISPLAY")) {
        changed.push(("WAYLAND_DISPLAY", Some(wayland)));
        changed.push(("GDK_BACKEND", std::env::var_os("GDK_BACKEND")));
        std::env::remove_var("WAYLAND_DISPLAY");
        std::env::set_var("GDK_BACKEND", "x11");
        FORCED_X11.store(true, Ordering::Relaxed);
    }
    let _ = DESKTOP_ENV.set(changed);
}

/// A command for another program, or for a fresh HompCord, with the
/// environment HompCord was started with instead of the X11 one `prefer_x11`
/// made for its own window. (A fresh HompCord started with that one would find
/// nothing to record, and its links would open under XWayland again.)
pub fn desktop_command(program: impl AsRef<OsStr>) -> std::process::Command {
    with_env(std::process::Command::new(program), DESKTOP_ENV.get().map(Vec::as_slice).unwrap_or_default())
}

fn with_env(mut cmd: std::process::Command, env: &[(&str, Option<OsString>)]) -> std::process::Command {
    for (name, value) in env {
        match value {
            Some(value) => cmd.env(name, value),
            None => cmd.env_remove(name),
        };
    }
    cmd
}

/// Before the window exists, on the UI thread: start GTK. Without it (no
/// display, libraries missing) everything but the embedded pages still works.
pub fn init() {
    if FORCED_X11.load(Ordering::Relaxed) {
        log::info!("linux: running as an X11 window (XWayland), for the embedded web pages");
    }
    match gtk::init() {
        Ok(()) => GTK_READY.store(true, Ordering::Relaxed),
        Err(e) => log::warn!("linux: GTK didn't start ({e}); Discord's login page and web players are unavailable"),
    }
}

/// As the window opens: X errors on any connection but the window's own are
/// left to GTK (the embedded web pages talk to X through a connection of
/// their own). Xlib has a single error handler for the whole process, winit's,
/// and winit keeps the last error it sees for its own next check; a stray
/// error from WebKitGTK as the login page opened (GLXBadWindow under
/// XWayland) made winit panic with "Failed to focus input context".
pub fn keep_x_errors_apart(cc: &eframe::CreationContext<'_>) {
    use raw_window_handle::{HasDisplayHandle, RawDisplayHandle};
    let Ok(handle) = cc.display_handle() else { return };
    let RawDisplayHandle::Xlib(xlib) = handle.as_raw() else { return };
    let Some(display) = xlib.display else { return };
    // (As a number: the hook must be Send, and only compares it.)
    let window_display = display.as_ptr() as usize;
    static LOGGED: AtomicBool = AtomicBool::new(false);
    winit::platform::x11::register_xlib_error_hook(Box::new(move |display, _event| {
        let others = display as usize != window_display;
        if others && !LOGGED.swap(true, Ordering::Relaxed) {
            log::info!("linux: an X error on the web pages' connection was left to GTK");
        }
        others
    }));
}

/// `Err` with a message for the person when web pages can't be shown.
pub fn web_pages_available() -> Result<(), String> {
    if GTK_READY.load(Ordering::Relaxed) {
        Ok(())
    } else {
        Err(crate::i18n::tr("Web pages need GTK and WebKitGTK (webkit2gtk 4.1), which couldn't be started.").into())
    }
}

/// Each frame: hand GTK its pending events. While a web page is open the
/// window keeps drawing (about 60 times a second) so the page stays live.
pub fn pump(ctx: &eframe::egui::Context, web_page_open: bool) {
    if !GTK_READY.load(Ordering::Relaxed) {
        return;
    }
    while gtk::events_pending() {
        gtk::main_iteration_do(false);
    }
    if web_page_open {
        ctx.request_repaint_after(Duration::from_millis(16));
    }
}

/// Open a folder in the file manager.
pub fn open_folder(dir: &std::path::Path) {
    let _ = desktop_command("xdg-open").arg(dir).spawn();
}

/// Open a web link in the person's browser. `false` when xdg-open couldn't be
/// started, so the caller can fall back to egui's opener.
pub fn open_url(url: &str) -> bool {
    match desktop_command("xdg-open").arg(url).spawn() {
        Ok(_) => true,
        Err(e) => {
            log::warn!("linux: xdg-open couldn't be started ({e})");
            false
        }
    }
}

// A second launch from the desktop should raise the existing window without
// interrupting an active call. Only an explicit restart replaces the process.
static SHOW: AtomicBool = AtomicBool::new(false);
static QUIT: AtomicBool = AtomicBool::new(false);
static UI: OnceLock<eframe::egui::Context> = OnceLock::new();

pub fn register_ui(ui: &eframe::egui::Context) {
    let _ = UI.set(ui.clone());
}

pub enum LaunchRequest {
    Show,
    Quit,
}

pub fn poll_launch() -> Option<LaunchRequest> {
    if QUIT.swap(false, Ordering::Relaxed) {
        Some(LaunchRequest::Quit)
    } else if SHOW.swap(false, Ordering::Relaxed) {
        Some(LaunchRequest::Show)
    } else {
        None
    }
}

const RAISE: &[u8; 5] = b"show\n";
const EXIT: &[u8; 5] = b"quit\n";

fn send_request(name: &SocketAddr, request: &[u8; 5], uid: u32) -> std::io::Result<()> {
    let mut socket = UnixStream::connect_addr(name)?;
    if peer_uid(&socket) != Some(uid) {
        return Err(std::io::ErrorKind::PermissionDenied.into());
    }
    socket.set_read_timeout(Some(Duration::from_secs(2)))?;
    socket.set_write_timeout(Some(Duration::from_secs(1)))?;
    socket.write_all(request)?;
    let mut ack = [0; 2];
    socket.read_exact(&mut ack)?;
    if &ack != b"ok" {
        return Err(std::io::ErrorKind::InvalidData.into());
    }
    Ok(())
}

/// Return true if another instance handled the launch. Bind first so two
/// simultaneous starts cannot both open the same profile.
pub fn hand_over(replace: bool) -> std::io::Result<bool> {
    // SAFETY: getuid has no preconditions.
    let uid = unsafe { libc::getuid() };
    let name = SocketAddr::from_abstract_name(format!("hompcord-desktop-{uid}"))?;
    let listener = match UnixListener::bind_addr(&name) {
        Ok(listener) => listener,
        Err(e) if e.kind() == std::io::ErrorKind::AddrInUse => {
            let sent = send_request(&name, if replace { EXIT } else { RAISE }, uid);
            if sent.is_ok() && !replace {
                return Ok(true);
            }
            // The first instance may already be shutting down.
            take(&name, Duration::from_secs(5))?
        }
        Err(e) => return Err(e),
    };
    std::thread::Builder::new().name("hompcord-instance".into()).spawn(move || loop {
        let show = wait_for_request(&listener, uid);
        let flag = if show { &SHOW } else { &QUIT };
        flag.store(true, Ordering::Relaxed);
        if let Some(ui) = UI.get() {
            ui.request_repaint();
        }
    })?;
    Ok(false)
}

/// Listen on `name` once it's free, waiting up to `wait` for the HompCord
/// holding it to exit.
fn take(name: &SocketAddr, wait: Duration) -> std::io::Result<UnixListener> {
    let deadline = Instant::now() + wait;
    loop {
        match UnixListener::bind_addr(name) {
            Err(e) if e.kind() == std::io::ErrorKind::AddrInUse && Instant::now() < deadline => {
                std::thread::sleep(Duration::from_millis(50));
            }
            taken => return taken,
        }
    }
}

/// Wait for an authenticated launch or restart request. Other users'
/// programs can reach an abstract socket too, and are ignored.
fn wait_for_request(listener: &UnixListener, uid: u32) -> bool {
    loop {
        let mut stream = match listener.accept() {
            Ok((stream, _)) => stream,
            Err(e) => {
                log::warn!("linux: the launch socket failed ({e})");
                std::thread::sleep(Duration::from_secs(1));
                continue;
            }
        };
        if peer_uid(&stream) != Some(uid) {
            continue;
        }
        let _ = stream.set_read_timeout(Some(Duration::from_secs(1)));
        let mut word = [0; 5];
        if stream.read_exact(&mut word).is_ok() && (&word == RAISE || &word == EXIT) {
            let _ = stream.set_write_timeout(Some(Duration::from_secs(1)));
            let _ = stream.write_all(b"ok");
            return &word == RAISE;
        }
    }
}

/// The user id of the process at the other end.
fn peer_uid(stream: &UnixStream) -> Option<u32> {
    let mut cred = libc::ucred { pid: 0, uid: 0, gid: 0 };
    let mut len = std::mem::size_of::<libc::ucred>() as libc::socklen_t;
    // SAFETY: the kernel writes at most `len` bytes into `cred`, which is
    // that size.
    let got = unsafe {
        libc::getsockopt(stream.as_raw_fd(), libc::SOL_SOCKET, libc::SO_PEERCRED, std::ptr::addr_of_mut!(cred).cast(), &mut len)
    };
    (got == 0).then_some(cred.uid)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn second_launch_raises_and_restart_replaces() {
        let name = SocketAddr::from_abstract_name(format!("hompcord-test-{}", std::process::id())).unwrap();
        // SAFETY: getuid has no preconditions.
        let uid = unsafe { libc::getuid() };
        let running = take(&name, Duration::ZERO).unwrap();
        assert!(take(&name, Duration::from_millis(50)).is_err());
        let answered = std::thread::spawn(move || {
            assert!(wait_for_request(&running, uid));
            assert!(!wait_for_request(&running, uid));
        });
        UnixStream::connect_addr(&name).unwrap().write_all(b"hello").unwrap();
        send_request(&name, RAISE, uid).unwrap();
        send_request(&name, EXIT, uid).unwrap();
        answered.join().unwrap();
        assert!(take(&name, Duration::ZERO).is_ok());
    }

    #[test]
    fn programs_hompcord_starts_get_the_desktop_environment_back() {
        // What `prefer_x11` records on a Wayland desktop where the person had
        // set GDK_BACKEND themselves but not WEBKIT_DISABLE_DMABUF_RENDERER.
        let env = [
            ("WEBKIT_DISABLE_DMABUF_RENDERER", None),
            ("WAYLAND_DISPLAY", Some(OsString::from("wayland-1"))),
            ("GDK_BACKEND", Some(OsString::from("wayland,x11"))),
        ];
        let cmd = with_env(std::process::Command::new("xdg-open"), &env);
        let got: Vec<_> = cmd.get_envs().collect();
        assert!(got.contains(&(OsStr::new("WAYLAND_DISPLAY"), Some(OsStr::new("wayland-1")))));
        assert!(got.contains(&(OsStr::new("GDK_BACKEND"), Some(OsStr::new("wayland,x11")))));
        // Set by HompCord, so taken away again.
        assert!(got.contains(&(OsStr::new("WEBKIT_DISABLE_DMABUF_RENDERER"), None)));

        // Unset before: removed rather than left as x11.
        let cmd = with_env(std::process::Command::new("xdg-open"), &[("GDK_BACKEND", None)]);
        let got: Vec<_> = cmd.get_envs().collect();
        assert_eq!(got.len(), 1);
        assert!(got.contains(&(OsStr::new("GDK_BACKEND"), None)));
    }
}
