//! C-ABI surface for HompCord iOS (`apps/ios`).
//!
//! All functions catch panics across the FFI boundary and return heap-allocated
//! UTF-8 JSON strings that callers must release with `homp_string_free`.

pub use homp_mobile::{hc_gradient_presets, hc_nitro_catalog, hc_ui_free, hc_ui_input, hc_ui_new, hc_ui_render};
mod calls;
mod demo;
mod account;
mod mobile_ready;
mod plugins;
mod theme;

use base64::Engine;
use demo::DemoState;
use discord::gateway::{self, GatewayCommand, GatewayEvent};
use discord::http::{self, Http, PageRequest, SearchQuery};
use discord::model::{AllowedMentions, Id, Message, MessageReference, OutgoingMessage, ReactionEmoji, Upload, UploadData};
use homp_plugins::{DeleteAction, HompPlugins};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, VecDeque};
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::PathBuf;
use std::sync::{Condvar, Mutex, OnceLock};
use std::time::Duration;
use tokio::runtime::Runtime;
use tokio::sync::mpsc::UnboundedSender;

const LOGIN_HANDOFF_JS: &str = include_str!("../../../apps/hompcord/src/login-handoff.js");
const MAX_CACHED_MESSAGES_PER_CHANNEL: usize = 200;
const MAX_FETCH_BYTES: usize = 24 * 1024 * 1024;
const MAX_EVENT_QUEUE: usize = 4096;

struct EventQueue {
    items: Mutex<VecDeque<String>>,
    notify: Condvar,
}

impl EventQueue {
    fn new() -> Self {
        Self {
            items: Mutex::new(VecDeque::new()),
            notify: Condvar::new(),
        }
    }

    fn push(&self, event: Value) {
        let text = event.to_string();
        if let Ok(mut q) = self.items.lock() {
            if q.len() >= MAX_EVENT_QUEUE {
                q.pop_front();
            }
            q.push_back(text);
            self.notify.notify_one();
        }
    }

    fn pop_wait(&self, timeout_ms: u32) -> Option<String> {
        let guard = self.items.lock().ok()?;
        let (mut guard, _) = self
            .notify
            .wait_timeout_while(guard, Duration::from_millis(timeout_ms as u64), |q| {
                q.is_empty()
            })
            .ok()?;
        guard.pop_front()
    }

    fn clear(&self) {
        if let Ok(mut q) = self.items.lock() {
            q.clear();
        }
    }
}

struct CoreState {
    runtime: Runtime,
    data_dir: PathBuf,
    _cache_dir: PathBuf,
    http: Http,
    plugins: Mutex<HompPlugins>,
    events: std::sync::Arc<EventQueue>,
    calls: Mutex<calls::Calls>,
    gateway_tx: Mutex<Option<UnboundedSender<GatewayCommand>>>,
    gateway_task: Mutex<Option<tokio::task::JoinHandle<()>>>,
    demo: Mutex<Option<DemoState>>,
    msg_cache: Mutex<HashMap<(Id, Id), Message>>,
    channel_order: Mutex<HashMap<Id, VecDeque<Id>>>,
    me_id: Mutex<Option<Id>>,
}

static CORE: OnceLock<CoreState> = OnceLock::new();

impl CoreState {
    fn cache_message(&self, msg: &Message) {
        let Ok(mut cache) = self.msg_cache.lock() else { return };
        let Ok(mut order) = self.channel_order.lock() else { return };
        let key = (msg.channel_id, msg.id);
        let existed = cache.insert(key, msg.clone()).is_some();
        if !existed {
            let deque = order.entry(msg.channel_id).or_default();
            deque.push_back(msg.id);
            while deque.len() > MAX_CACHED_MESSAGES_PER_CHANNEL {
                if let Some(old_id) = deque.pop_front() {
                    cache.remove(&(msg.channel_id, old_id));
                }
            }
        }
    }

    fn cached_message(&self, channel: Id, id: Id) -> Option<Message> {
        self.msg_cache.lock().ok()?.get(&(channel, id)).cloned()
    }

    fn remove_cached(&self, channel: Id, id: Id) {
        if let Ok(mut cache) = self.msg_cache.lock() {
            cache.remove(&(channel, id));
        }
    }

    fn clear_session_caches(&self) {
        if let Ok(mut cache) = self.msg_cache.lock() {
            cache.clear();
        }
        if let Ok(mut order) = self.channel_order.lock() {
            order.clear();
        }
        if let Ok(mut me) = self.me_id.lock() {
            *me = None;
        }
        if let Ok(mut p) = self.plugins.lock() {
            p.set_me(None);
        }
    }

    fn is_demo(&self) -> bool {
        self.demo.lock().ok().is_some_and(|d| d.is_some())
    }

    fn reset_calls(&self) {
        if let Ok(mut calls) = self.calls.lock() { calls.reset(self); }
    }

    fn stop_session(&self) {
        self.reset_calls();
        if let Ok(mut tx) = self.gateway_tx.lock() {
            if let Some(sender) = tx.take() {
                let _ = sender.send(GatewayCommand::Shutdown);
            }
        }
        if let Ok(mut handle) = self.gateway_task.lock() {
            if let Some(h) = handle.take() {
                h.abort();
            }
        }
        if let Ok(mut demo) = self.demo.lock() {
            *demo = None;
        }
        self.http.set_session_live(false);
        self.clear_session_caches();
        self.events.clear();
    }

    fn process_incoming_dispatch(&self, name: &str, mut data: Value) {
        if matches!(name, "READY" | "VOICE_STATE_UPDATE" | "VOICE_SERVER_UPDATE" | "STREAM_CREATE"
            | "STREAM_SERVER_UPDATE" | "STREAM_DELETE" | "CALL_DELETE") {
            if let Ok(mut calls) = self.calls.lock() { calls.dispatch(self, name, &data); }
            if matches!(name, "VOICE_SERVER_UPDATE" | "STREAM_SERVER_UPDATE") { return; }
        }
        match name {
            "READY" => {
                mobile_ready::expand(&mut data);
                if let Some(me) = data["user"]["id"].as_str().and_then(|s| s.parse::<u64>().ok()).map(Id) {
                    if let Ok(mut m) = self.me_id.lock() {
                        *m = Some(me);
                    }
                    if let Ok(mut p) = self.plugins.lock() {
                        p.set_me(Some(me));
                    }
                }
                self.events.push(json!({ "type": "dispatch", "name": name, "data": data }));
            }
            "MESSAGE_CREATE" => {
                if let Ok(mut msg) = serde_json::from_value::<Message>(data.clone()) {
                    if let Ok(mut p) = self.plugins.lock() {
                        p.message_create(&mut msg);
                    }
                    self.cache_message(&msg);
                    self.events.push(json!({
                        "type": "dispatch",
                        "name": "MESSAGE_CREATE",
                        "data": plugins::message_to_json(&msg),
                    }));
                } else {
                    self.events.push(json!({ "type": "dispatch", "name": name, "data": data }));
                }
            }
            "MESSAGE_UPDATE" => {
                let ch = Id::from_value(&data["channel_id"]);
                let id = Id::from_value(&data["id"]);
                if let (Some(ch), Some(id)) = (ch, id) {
                    if let Some(old) = self.cached_message(ch, id) {
                        let mut updated = old.clone();
                        updated.apply_partial(&data);
                        if let Ok(mut p) = self.plugins.lock() {
                            p.message_update(&old, &mut updated);
                        }
                        self.cache_message(&updated);
                        self.events.push(json!({
                            "type": "dispatch",
                            "name": "MESSAGE_UPDATE",
                            "data": plugins::message_to_json(&updated),
                        }));
                        return;
                    }
                }
                self.events.push(json!({ "type": "dispatch", "name": name, "data": data }));
            }
            "MESSAGE_DELETE" => {
                let ch = Id::from_value(&data["channel_id"]);
                let id = Id::from_value(&data["id"]);
                if let (Some(ch), Some(id)) = (ch, id) {
                    if let Some(mut msg) = self.cached_message(ch, id) {
                        let action = self
                            .plugins
                            .lock()
                            .map(|mut p| p.message_delete(&mut msg))
                            .unwrap_or(DeleteAction::Remove);
                        if action == DeleteAction::Keep {
                            self.cache_message(&msg);
                            self.events.push(json!({
                                "type": "dispatch",
                                "name": "MESSAGE_UPDATE",
                                "data": plugins::message_to_json(&msg),
                            }));
                            return;
                        }
                        self.remove_cached(ch, id);
                    }
                }
                self.events.push(json!({ "type": "dispatch", "name": name, "data": data }));
            }
            _ => {
                if name == "GUILD_CREATE" {
                    if let Some(me) = self.me_id.lock().ok().and_then(|guard| *guard) {
                        mobile_ready::mark_visibility(&mut data, me);
                    }
                }
                self.events.push(json!({ "type": "dispatch", "name": name, "data": data }));
            }
        }
    }
}

fn core() -> Result<&'static CoreState, String> {
    CORE.get().ok_or_else(|| "homp_init has not been called yet".to_string())
}

fn c_str_opt<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }.to_str().ok()
}

fn into_c_string(val: Value) -> *mut c_char {
    let text = val.to_string();
    CString::new(text).unwrap_or_else(|_| CString::new("{\"error\":\"nul byte in json\"}").unwrap()).into_raw()
}

fn err_json(msg: impl ToString) -> Value {
    json!({ "ok": false, "error": msg.to_string() })
}

fn run_ffi(f: impl FnOnce() -> Result<Value, String>) -> *mut c_char {
    let out = match catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(v)) => v,
        Ok(Err(e)) => err_json(e),
        Err(_) => err_json("internal panic in homp_ffi"),
    };
    into_c_string(out)
}

fn apply_identity(languages_json: Option<&str>, timezone: Option<&str>) {
    if let Some(raw) = languages_json.filter(|s| !s.trim().is_empty()) {
        if let Ok(langs) = serde_json::from_str::<Vec<String>>(raw) {
            discord::fingerprint::set_languages(&langs);
        }
    }
    if let Some(tz) = timezone.filter(|s| !s.trim().is_empty()) {
        discord::fingerprint::set_timezone(tz);
    }
}

fn is_ascii_alnum(s: &str) -> bool {
    !s.is_empty() && s.len() <= 128 && s.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
}

#[no_mangle]
pub extern "C" fn homp_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[no_mangle]
pub extern "C" fn homp_init(
    data_dir: *const c_char,
    cache_dir: *const c_char,
    languages_json: *const c_char,
    timezone: *const c_char,
) -> *mut c_char {
    run_ffi(|| {
        apply_identity(c_str_opt(languages_json), c_str_opt(timezone));
        if let Some(state) = CORE.get() {
            return Ok(json!({
                "ok": true,
                "version": env!("CARGO_PKG_VERSION"),
                "plugins_count": state.plugins.lock().map(|p| p.entries().len()).unwrap_or(0),
                "build_number": discord::fingerprint::client_build_number(),
            }));
        }

        let data = c_str_opt(data_dir)
            .filter(|s| !s.is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| std::env::temp_dir().join("hompcord-ios"));
        let cache = c_str_opt(cache_dir)
            .filter(|s| !s.is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| data.join("cache"));

        std::fs::create_dir_all(&data).map_err(|e| format!("couldn't create data_dir: {e}"))?;
        std::fs::create_dir_all(&cache).map_err(|e| format!("couldn't create cache_dir: {e}"))?;

        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .map_err(|e| format!("couldn't start tokio runtime: {e}"))?;

        let plugins_path = data.join("homp_plugins.json");
        let loaded_plugins = HompPlugins::load_hompcord(Some(plugins_path));
        let count = loaded_plugins.entries().len();

        let state = CoreState {
            runtime,
            data_dir: data,
            _cache_dir: cache,
            http: Http::new(None),
            plugins: Mutex::new(loaded_plugins),
            events: std::sync::Arc::new(EventQueue::new()),
            calls: Mutex::default(),
            gateway_tx: Mutex::new(None),
            gateway_task: Mutex::new(None),
            demo: Mutex::new(None),
            msg_cache: Mutex::new(HashMap::new()),
            channel_order: Mutex::new(HashMap::new()),
            me_id: Mutex::new(None),
        };
        let events = state.events.clone();
        state.http.on_login_refused(move || {
            events.push(json!({ "type": "auth_failed", "reason": "Discord refused the login (401)" }));
        });
        let _ = CORE.set(state);

        Ok(json!({
            "ok": true,
            "version": env!("CARGO_PKG_VERSION"),
            "plugins_count": count,
            "build_number": discord::fingerprint::client_build_number(),
        }))
    })
}

#[no_mangle]
pub extern "C" fn homp_set_identity(languages_json: *const c_char, timezone: *const c_char) -> *mut c_char {
    run_ffi(|| {
        apply_identity(c_str_opt(languages_json), c_str_opt(timezone));
        Ok(json!({
            "ok": true,
            "languages": discord::fingerprint::languages(),
            "timezone": discord::fingerprint::timezone(),
            "user_agent": discord::fingerprint::user_agent(),
            "os": discord::fingerprint::os_name(),
        }))
    })
}

#[no_mangle]
pub extern "C" fn homp_fetch_client_build_number() -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let build = state
            .runtime
            .block_on(discord::fingerprint::fetch_client_build_number())
            .map_err(|e| e.to_string())?;
        discord::fingerprint::set_client_build_number(build);
        Ok(json!({ "ok": true, "build_number": build }))
    })
}

#[no_mangle]
pub extern "C" fn homp_get_version() -> *mut c_char {
    run_ffi(|| {
        Ok(json!({
            "ok": true,
            "version": env!("CARGO_PKG_VERSION"),
            "rust_target": std::env::consts::ARCH,
            "os": std::env::consts::OS,
        }))
    })
}

#[no_mangle]
pub extern "C" fn homp_token_tag(token: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let tok = c_str_opt(token).ok_or_else(|| "missing token".to_string())?;
        let digest = Sha256::digest(tok.as_bytes());
        Ok(json!({ "ok": true, "tag": hex::encode(&digest[..4]) }))
    })
}

#[no_mangle]
pub extern "C" fn homp_login_handoff_js(
    capability: *const c_char,
    answer_fn: *const c_char,
    max_request: u32,
) -> *mut c_char {
    run_ffi(|| {
        let cap = c_str_opt(capability).ok_or_else(|| "missing capability".to_string())?;
        let ans = c_str_opt(answer_fn).ok_or_else(|| "missing answer_fn".to_string())?;
        if !is_ascii_alnum(cap) || !is_ascii_alnum(ans) {
            return Err("capability and answer_fn must be ASCII alphanumeric".into());
        }
        let max_req = (max_request as usize).clamp(4096, 512 * 1024);
        let shim = "if(!window.ipc&&window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.hompLogin){window.ipc={postMessage:function(m){window.webkit.messageHandlers.hompLogin.postMessage(String(m));}};}\n";
        let script = LOGIN_HANDOFF_JS
            .replace("__HOMPCORD_LOGIN_CAPABILITY__", cap)
            .replace("__HOMPCORD_ANSWER__", ans)
            .replace("__HOMPCORD_MAX_REQUEST__", &max_req.to_string());
        Ok(json!({ "ok": true, "js": format!("{shim}{script}") }))
    })
}

#[no_mangle]
pub extern "C" fn homp_login_page_request(req_json: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let raw = c_str_opt(req_json).ok_or_else(|| "missing req_json".to_string())?;
        let req: PageRequest = serde_json::from_str(raw).map_err(|e| format!("invalid page request: {e}"))?;
        let url = req.url.clone();
        match state.runtime.block_on(http::page_request(&req)) {
            Ok(answer) => {
                if let Some(login) = answer.login(&url) {
                    if let Some(locale) = &login.locale {
                        http::set_account_locale(locale);
                    }
                    Ok(json!({
                        "ok": true,
                        "status": "held",
                        "token": login.token,
                        "locale": login.locale,
                        "required_actions": login.required_actions,
                    }))
                } else {
                    let safe = answer.for_page(&url);
                    Ok(json!({
                        "ok": true,
                        "status": "answer",
                        "answer": safe,
                    }))
                }
            }
            Err(e) => Ok(json!({
                "ok": false,
                "status": "error",
                "error": e.to_string(),
            })),
        }
    })
}

#[no_mangle]
pub extern "C" fn homp_start_demo() -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        state.stop_session();
        let demo = DemoState::new();
        let ready = demo.ready_payload();
        if let Ok(mut d) = state.demo.lock() {
            *d = Some(demo);
        }
        state.events.push(json!({ "type": "connecting" }));
        state.process_incoming_dispatch("READY", ready);
        state.events.push(json!({ "type": "connected", "demo": true }));
        Ok(json!({ "ok": true, "demo": true }))
    })
}

#[no_mangle]
pub extern "C" fn homp_start_session(token: *const c_char, status: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let tok = c_str_opt(token)
            .map(str::trim)
            .filter(|s| (16..=2048).contains(&s.len()))
            .ok_or_else(|| "invalid token".to_string())?
            .to_string();
        let initial_status = c_str_opt(status).unwrap_or("online");
        let clean_status = match initial_status {
            "idle" | "dnd" | "invisible" => initial_status,
            _ => "online",
        };

        state.stop_session();
        state.http.set_token(tok.clone());
        state.events.push(json!({ "type": "connecting" }));

        let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
        if let Ok(mut guard) = state.gateway_tx.lock() {
            *guard = Some(tx);
        }
        let presence = json!({
            "status": clean_status,
            "since": 0,
            "activities": [],
            "afk": false
        });
        let events = state.events.clone();
        let handle = state.runtime.spawn(async move {
            gateway::run(tok, presence, rx, move |ev| {
                let Some(st) = CORE.get() else { return };
                match ev {
                    GatewayEvent::Connecting => {
                        st.reset_calls();
                        st.http.set_session_live(false);
                        events.push(json!({ "type": "connecting" }));
                    }
                    GatewayEvent::Connected => {
                        st.http.set_session_live(true);
                        events.push(json!({ "type": "connected", "demo": false }));
                    }
                    GatewayEvent::TokenRefreshed(new_tok) => {
                        st.http.set_token(new_tok.clone());
                        events.push(json!({ "type": "token_refreshed", "token": new_tok }));
                    }
                    GatewayEvent::Dispatch { name, data } => {
                        st.process_incoming_dispatch(&name, data);
                    }
                    GatewayEvent::Disconnected { reason } => {
                        st.reset_calls();
                        st.http.set_session_live(false);
                        events.push(json!({ "type": "disconnected", "reason": reason }));
                    }
                    GatewayEvent::AuthFailed => {
                        st.reset_calls();
                        st.http.set_session_live(false);
                        events.push(json!({ "type": "auth_failed", "reason": "Gateway rejected login (4004)" }));
                    }
                    GatewayEvent::Fatal(reason) => {
                        st.reset_calls();
                        st.http.set_session_live(false);
                        events.push(json!({ "type": "fatal", "reason": reason }));
                    }
                }
            })
            .await;
        });
        if let Ok(mut h) = state.gateway_task.lock() {
            *h = Some(handle);
        }
        Ok(json!({ "ok": true, "demo": false }))
    })
}

#[no_mangle]
pub extern "C" fn homp_stop_session() -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        state.stop_session();
        Ok(json!({ "ok": true }))
    })
}

#[no_mangle]
pub extern "C" fn homp_logout() -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        if !state.is_demo() {
            let _ = state.runtime.block_on(state.http.logout());
        }
        state.stop_session();
        Ok(json!({ "ok": true }))
    })
}

#[no_mangle]
pub extern "C" fn hc_within_message_group(earlier: u64, current: u64) -> bool {
    Id(current).within_group_of(Id(earlier))
}

#[no_mangle]
pub extern "C" fn homp_poll_event(timeout_ms: u32) -> *mut c_char {
    let Ok(Some(msg)) = catch_unwind(|| CORE.get()?.events.pop_wait(timeout_ms.min(5000))) else {
        return std::ptr::null_mut();
    };
    CString::new(msg).map(CString::into_raw).unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn homp_send_gateway_presence(
    status: *const c_char,
    custom_text: *const c_char,
    custom_emoji: *const c_char,
) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let st = match c_str_opt(status).unwrap_or("online") {
            "idle" => "idle",
            "dnd" => "dnd",
            "invisible" => "invisible",
            _ => "online",
        };
        let text = c_str_opt(custom_text).map(str::trim).filter(|s| !s.is_empty());
        let emoji = c_str_opt(custom_emoji).map(str::trim).filter(|s| !s.is_empty());

        let activities = match (text, emoji) {
            (None, None) => json!([]),
            (t, e) => json!([{
                "type": 4,
                "name": "Custom Status",
                "state": t,
                "emoji": e.map(|n| json!({ "name": n }))
            }]),
        };

        if let Ok(mut demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_mut() {
                demo.set_presence(st, text.map(String::from));
                state.events.push(json!({
                    "type": "dispatch",
                    "name": "SESSIONS_REPLACE",
                    "data": [{ "session_id": "all", "status": st, "activities": activities }],
                }));
                return Ok(json!({ "ok": true }));
            }
        }

        let payload = json!({
            "status": st,
            "since": 0,
            "activities": activities,
            "afk": false
        });
        if let Ok(tx) = state.gateway_tx.lock() {
            if let Some(sender) = tx.as_ref() {
                let _ = sender.send(GatewayCommand::Presence(payload));
            }
        }
        Ok(json!({ "ok": true }))
    })
}

#[no_mangle]
pub extern "C" fn homp_subscribe_guild(guild_id: *const c_char, channel_id: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        if state.is_demo() {
            return Ok(json!({ "ok": true }));
        }
        let guild = plugins::parse_id(c_str_opt(guild_id).unwrap_or(""))?;
        let channel = plugins::parse_id(c_str_opt(channel_id).unwrap_or(""))?;
        let payload = json!({
            "op": 37,
            "d": {
                "subscriptions": {
                    guild.to_string(): {
                        "typing": true,
                        "activities": true,
                        "threads": true,
                        "channels": {
                            channel.to_string(): [[0, 99]]
                        }
                    }
                }
            }
        });
        if let Ok(tx) = state.gateway_tx.lock() {
            if let Some(sender) = tx.as_ref() {
                let _ = sender.send(GatewayCommand::Send(payload));
            }
        }
        Ok(json!({ "ok": true }))
    })
}

#[no_mangle]
pub extern "C" fn homp_fetch_messages(
    channel_id: *const c_char,
    before_id: *const c_char,
    limit: u8,
) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let channel = plugins::parse_id(c_str_opt(channel_id).unwrap_or(""))?;
        let before = c_str_opt(before_id)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(plugins::parse_id)
            .transpose()?;
        let lim = limit.clamp(1, 100);

        let msgs: Vec<Message> = if let Ok(demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_ref() {
                if before.is_some() {
                    Vec::new()
                } else {
                    demo.messages(channel)
                }
            } else {
                drop(demo_guard);
                state
                    .runtime
                    .block_on(state.http.messages(channel, before, lim))
                    .map_err(|e| e.to_string())?
            }
        } else {
            return Err("demo lock poisoned".into());
        };

        let mut out = Vec::with_capacity(msgs.len());
        for mut msg in msgs {
            if let Some(cached) = state.cached_message(msg.channel_id, msg.id) {
                if cached.meta.deleted || !cached.meta.edit_history.is_empty() {
                    msg.meta = cached.meta;
                }
            }
            state.cache_message(&msg);
            out.push(plugins::message_to_json(&msg));
        }
        Ok(json!({ "ok": true, "messages": out }))
    })
}

#[derive(Deserialize)]
struct AttachmentSpec {
    path: String,
    filename: Option<String>,
    description: Option<String>,
}

#[derive(Deserialize)]
struct SendPayload {
    channel_id: String,
    content: String,
    #[serde(default)]
    reply_to_message_id: Option<String>,
    #[serde(default)]
    reply_to_guild_id: Option<String>,
    #[serde(default = "default_true")]
    reply_mention: bool,
    #[serde(default)]
    tts: bool,
    #[serde(default)]
    flags: u64,
    #[serde(default)]
    attachment_paths: Vec<AttachmentSpec>,
}

fn default_true() -> bool {
    true
}

#[no_mangle]
pub extern "C" fn homp_send_message(payload_json: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let raw = c_str_opt(payload_json).ok_or_else(|| "missing payload_json".to_string())?;
        let spec: SendPayload = serde_json::from_str(raw).map_err(|e| format!("invalid send payload: {e}"))?;
        let channel = plugins::parse_id(&spec.channel_id)?;

        let mut uploads = Vec::new();
        for item in &spec.attachment_paths {
            let p = PathBuf::from(&item.path);
            let filename = item
                .filename
                .clone()
                .filter(|s| !s.trim().is_empty())
                .or_else(|| p.file_name().map(|n| n.to_string_lossy().into_owned()))
                .unwrap_or_else(|| "file.bin".into());
            uploads.push(Upload {
                filename,
                description: item.description.clone().filter(|s| !s.trim().is_empty()),
                data: UploadData::Disk(p),
            });
        }

        let reference = if let Some(ref msg_id_str) = spec.reply_to_message_id.filter(|s| !s.trim().is_empty()) {
            let message_id = plugins::parse_id(msg_id_str)?;
            let guild_id = spec
                .reply_to_guild_id
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .map(plugins::parse_id)
                .transpose()?;
            Some(MessageReference {
                guild_id,
                channel_id: channel,
                message_id,
                kind: 0,
                forward_only: None,
            })
        } else {
            None
        };

        let allowed_mentions = reference.as_ref().map(|_| AllowedMentions {
            parse: vec!["users".into(), "roles".into(), "everyone".into()],
            replied_user: spec.reply_mention,
        });

        let nonce = {
            let ms = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_millis() as u64)
                .unwrap_or(0);
            Id::from_timestamp_ms(ms).0.to_string()
        };

        let mut outgoing = OutgoingMessage {
            channel_id: channel,
            content: spec.content,
            nonce,
            tts: spec.tts,
            flags: spec.flags,
            message_reference: reference,
            allowed_mentions,
            uploads,
            ..Default::default()
        };

        // Run all enabled homp_plugins `before_send` hooks (ClearUrls, SendTimestamps, TextReplace, SilentMessageToggle, FakeNitro, AnonymiseFileNames, Unindent, ...)
        let proceed = state
            .plugins
            .lock()
            .map(|mut p| p.before_send(&mut outgoing))
            .unwrap_or(true);
        if !proceed {
            return Ok(json!({ "ok": true, "cancelled": true }));
        }

        if let Ok(mut demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_mut() {
                let (sent, bot_reply) = demo.send_message(&outgoing);
                let sent_json = plugins::message_to_json(&sent);
                state.cache_message(&sent);
                state.events.push(json!({
                    "type": "dispatch",
                    "name": "MESSAGE_CREATE",
                    "data": sent_json,
                }));
                if let Some(reply) = bot_reply {
                    let rj = plugins::message_to_json(&reply);
                    state.cache_message(&reply);
                    state.events.push(json!({
                        "type": "dispatch",
                        "name": "MESSAGE_CREATE",
                        "data": rj,
                    }));
                }
                return Ok(json!({ "ok": true, "message": sent_json }));
            }
        }

        let sent = state
            .runtime
            .block_on(state.http.send_message(&outgoing))
            .map_err(|e| e.to_string())?;
        state.cache_message(&sent);
        Ok(json!({ "ok": true, "message": plugins::message_to_json(&sent) }))
    })
}

#[no_mangle]
pub extern "C" fn homp_edit_message(
    channel_id: *const c_char,
    message_id: *const c_char,
    content: *const c_char,
) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let channel = plugins::parse_id(c_str_opt(channel_id).unwrap_or(""))?;
        let msg_id = plugins::parse_id(c_str_opt(message_id).unwrap_or(""))?;
        let mut text = c_str_opt(content).unwrap_or("").to_string();

        let proceed = state
            .plugins
            .lock()
            .map(|mut p| p.before_edit(channel, &mut text))
            .unwrap_or(true);
        if !proceed {
            return Ok(json!({ "ok": true, "cancelled": true }));
        }

        if let Ok(mut demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_mut() {
                let (old, mut updated) = demo.edit_message(channel, msg_id, &text)?;
                if let Ok(mut p) = state.plugins.lock() {
                    p.message_update(&old, &mut updated);
                }
                state.cache_message(&updated);
                let out = plugins::message_to_json(&updated);
                state.events.push(json!({
                    "type": "dispatch",
                    "name": "MESSAGE_UPDATE",
                    "data": out,
                }));
                return Ok(json!({ "ok": true, "message": out }));
            }
        }

        let mut updated = state
            .runtime
            .block_on(state.http.edit_message(channel, msg_id, &text))
            .map_err(|e| e.to_string())?;
        if let Some(old) = state.cached_message(channel, msg_id) {
            if let Ok(mut p) = state.plugins.lock() {
                p.message_update(&old, &mut updated);
            }
        }
        state.cache_message(&updated);
        Ok(json!({ "ok": true, "message": plugins::message_to_json(&updated) }))
    })
}

#[no_mangle]
pub extern "C" fn homp_delete_message(channel_id: *const c_char, message_id: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let channel = plugins::parse_id(c_str_opt(channel_id).unwrap_or(""))?;
        let msg_id = plugins::parse_id(c_str_opt(message_id).unwrap_or(""))?;

        if let Ok(mut demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_mut() {
                if let Some(mut removed) = demo.delete_message(channel, msg_id) {
                    let keep = state
                        .plugins
                        .lock()
                        .map(|mut p| p.message_delete(&mut removed))
                        .unwrap_or(DeleteAction::Remove);
                    if keep == DeleteAction::Keep {
                        state.cache_message(&removed);
                        let out = plugins::message_to_json(&removed);
                        state.events.push(json!({
                            "type": "dispatch",
                            "name": "MESSAGE_UPDATE",
                            "data": out,
                        }));
                    } else {
                        state.remove_cached(channel, msg_id);
                        state.events.push(json!({
                            "type": "dispatch",
                            "name": "MESSAGE_DELETE",
                            "data": { "channel_id": channel.to_string(), "id": msg_id.to_string() },
                        }));
                    }
                }
                return Ok(json!({ "ok": true }));
            }
        }

        state
            .runtime
            .block_on(state.http.delete_message(channel, msg_id))
            .map_err(|e| e.to_string())?;
        Ok(json!({ "ok": true }))
    })
}

#[no_mangle]
pub extern "C" fn homp_toggle_reaction(
    channel_id: *const c_char,
    message_id: *const c_char,
    emoji_json: *const c_char,
    add: bool,
) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let channel = plugins::parse_id(c_str_opt(channel_id).unwrap_or(""))?;
        let msg_id = plugins::parse_id(c_str_opt(message_id).unwrap_or(""))?;
        let emoji: ReactionEmoji =
            serde_json::from_str(c_str_opt(emoji_json).unwrap_or("{}")).map_err(|e| format!("invalid emoji: {e}"))?;

        if let Ok(mut demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_mut() {
                if let Some(updated) = demo.toggle_reaction(channel, msg_id, &emoji, add) {
                    state.cache_message(&updated);
                    state.events.push(json!({
                        "type": "dispatch",
                        "name": "MESSAGE_UPDATE",
                        "data": plugins::message_to_json(&updated),
                    }));
                }
                return Ok(json!({ "ok": true }));
            }
        }

        state
            .runtime
            .block_on(state.http.react(channel, msg_id, &emoji, add, false, "Message Inline"))
            .map_err(|e| e.to_string())?;
        Ok(json!({ "ok": true }))
    })
}

#[no_mangle]
pub extern "C" fn homp_trigger_typing(channel_id: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let channel = plugins::parse_id(c_str_opt(channel_id).unwrap_or(""))?;
        let allowed = state
            .plugins
            .lock()
            .map(|mut p| p.typing(channel))
            .unwrap_or(true);
        if !allowed || state.is_demo() {
            return Ok(json!({ "ok": true, "suppressed": !allowed }));
        }
        let _ = state.runtime.block_on(state.http.trigger_typing(channel));
        Ok(json!({ "ok": true, "suppressed": false }))
    })
}

#[no_mangle]
pub extern "C" fn homp_should_reply_mention(channel_id: *const c_char, author_id: *const c_char) -> bool {
    catch_unwind(|| {
        let state = CORE.get()?;
        let channel = plugins::parse_id(c_str_opt(channel_id)?).ok()?;
        let author = plugins::parse_id(c_str_opt(author_id)?).ok()?;
        Some(
            state
                .plugins
                .lock()
                .map(|mut p| p.reply_mention(channel, author))
                .unwrap_or(true),
        )
    })
    .ok()
    .flatten()
    .unwrap_or(true)
}

#[no_mangle]
pub extern "C" fn homp_fetch_user_profile(user_id: *const c_char, guild_id: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let user = plugins::parse_id(c_str_opt(user_id).unwrap_or(""))?;
        let guild = c_str_opt(guild_id)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(plugins::parse_id)
            .transpose()?;

        if let Ok(demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_ref() {
                return Ok(json!({ "ok": true, "profile": demo.user_profile(user, guild) }));
            }
        }

        let profile = state
            .runtime
            .block_on(state.http.user_profile(user, guild))
            .map_err(|e| e.to_string())?;
        Ok(json!({ "ok": true, "profile": profile }))
    })
}

#[no_mangle]
pub extern "C" fn homp_open_dm(user_id: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let user = plugins::parse_id(c_str_opt(user_id).unwrap_or(""))?;
        if let Ok(demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_ref() {
                return Ok(json!({ "ok": true, "channel": demo.open_dm(user) }));
            }
        }
        let ch = state
            .runtime
            .block_on(state.http.open_dm(user))
            .map_err(|e| e.to_string())?;
        Ok(json!({ "ok": true, "channel": ch }))
    })
}

#[no_mangle]
pub extern "C" fn homp_fetch_pins(channel_id: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let channel = plugins::parse_id(c_str_opt(channel_id).unwrap_or(""))?;
        let msgs = if let Ok(demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_ref() {
                demo.pins(channel)
            } else {
                drop(demo_guard);
                state
                    .runtime
                    .block_on(state.http.pins(channel, None))
                    .map_err(|e| e.to_string())?
                    .messages
            }
        } else {
            return Err("demo lock poisoned".into());
        };
        let out: Vec<Value> = msgs.iter().map(plugins::message_to_json).collect();
        Ok(json!({ "ok": true, "messages": out }))
    })
}

#[no_mangle]
pub extern "C" fn homp_set_pinned(channel_id: *const c_char, message_id: *const c_char, pinned: bool) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let channel = plugins::parse_id(c_str_opt(channel_id).unwrap_or(""))?;
        let msg_id = plugins::parse_id(c_str_opt(message_id).unwrap_or(""))?;
        if let Ok(mut demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_mut() {
                if let Some(updated) = demo.set_pinned(channel, msg_id, pinned) {
                    state.cache_message(&updated);
                    state.events.push(json!({
                        "type": "dispatch",
                        "name": "MESSAGE_UPDATE",
                        "data": plugins::message_to_json(&updated),
                    }));
                }
                return Ok(json!({ "ok": true }));
            }
        }
        state
            .runtime
            .block_on(state.http.set_pinned(channel, msg_id, pinned))
            .map_err(|e| e.to_string())?;
        Ok(json!({ "ok": true }))
    })
}

#[no_mangle]
pub extern "C" fn homp_ack_message(channel_id: *const c_char, message_id: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        if state.is_demo() {
            return Ok(json!({ "ok": true }));
        }
        let channel = plugins::parse_id(c_str_opt(channel_id).unwrap_or(""))?;
        let msg_id = plugins::parse_id(c_str_opt(message_id).unwrap_or(""))?;
        let _ = state
            .runtime
            .block_on(state.http.ack(channel, msg_id, None));
        Ok(json!({ "ok": true }))
    })
}

#[no_mangle]
pub extern "C" fn homp_search_messages(
    guild_id: *const c_char,
    channel_id: *const c_char,
    query: *const c_char,
) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let guild = c_str_opt(guild_id)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(plugins::parse_id)
            .transpose()?;
        let channel = c_str_opt(channel_id)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(plugins::parse_id)
            .transpose()?;
        let text = c_str_opt(query).unwrap_or("").trim().to_string();

        if let Ok(demo_guard) = state.demo.lock() {
            if let Some(demo) = demo_guard.as_ref() {
                let hits = demo.search(guild, channel, &text);
                let out: Vec<Value> = hits.iter().map(plugins::message_to_json).collect();
                return Ok(json!({ "ok": true, "total": out.len(), "messages": out }));
            }
        }

        let mut q = SearchQuery {
            content: text,
            ..Default::default()
        };
        if let Some(ch) = channel {
            q.channel_id.push(ch);
        }
        let (total, hits) = if let Some(g) = guild {
            let ch = channel.unwrap_or(g);
            state
                .runtime
                .block_on(state.http.search(Some(g), ch, &q))
                .map_err(|e| e.to_string())?
        } else if let Some(ch) = channel {
            state
                .runtime
                .block_on(state.http.search(None, ch, &q))
                .map_err(|e| e.to_string())?
        } else {
            state
                .runtime
                .block_on(state.http.search_dms(&q))
                .map_err(|e| e.to_string())?
        };
        let out: Vec<Value> = hits.iter().map(plugins::message_to_json).collect();
        Ok(json!({ "ok": true, "total": total, "messages": out }))
    })
}

#[no_mangle]
pub extern "C" fn homp_fetch_bytes(url: *const c_char, max_bytes: u32) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let raw_url = c_str_opt(url).ok_or_else(|| "missing url".to_string())?;
        if !raw_url.starts_with("https://") {
            return Err("Only https:// URLs are allowed.".into());
        }
        let limit = (max_bytes as usize).clamp(1024, MAX_FETCH_BYTES);
        let client = state.http.plain_client().clone();
        let (content_type, bytes) = state.runtime.block_on(async move {
            let mut resp = client
                .get(raw_url)
                .send()
                .await
                .map_err(|e| e.without_url().to_string())?
                .error_for_status()
                .map_err(|e| e.without_url().to_string())?;
            let ct = resp
                .headers()
                .get(reqwest::header::CONTENT_TYPE)
                .and_then(|v| v.to_str().ok())
                .unwrap_or("application/octet-stream")
                .to_string();
            let mut buf = Vec::new();
            while let Some(chunk) = resp.chunk().await.map_err(|e| e.without_url().to_string())? {
                if buf.len() + chunk.len() > limit {
                    return Err(format!("Response exceeds {limit} byte limit."));
                }
                buf.extend_from_slice(&chunk);
            }
            Ok::<_, String>((ct, buf))
        })?;
        let b64 = base64::engine::general_purpose::STANDARD.encode(bytes);
        Ok(json!({ "ok": true, "content_type": content_type, "data_base64": b64 }))
    })
}

#[no_mangle]
pub extern "C" fn homp_plugins_list() -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let p = state.plugins.lock().map_err(|_| "plugins lock poisoned".to_string())?;
        Ok(plugins::list_plugins_json(&p))
    })
}

#[no_mangle]
pub extern "C" fn homp_plugin_set_enabled(plugin_id: *const c_char, enabled: bool) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let id = c_str_opt(plugin_id).ok_or_else(|| "missing plugin_id".to_string())?;
        let mut p = state.plugins.lock().map_err(|_| "plugins lock poisoned".to_string())?;
        plugins::set_enabled(&mut p, id, enabled)
    })
}

#[no_mangle]
pub extern "C" fn homp_plugin_set_setting(
    plugin_id: *const c_char,
    key: *const c_char,
    value_json: *const c_char,
) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let id = c_str_opt(plugin_id).ok_or_else(|| "missing plugin_id".to_string())?;
        let k = c_str_opt(key).ok_or_else(|| "missing key".to_string())?;
        let val = c_str_opt(value_json).ok_or_else(|| "missing value_json".to_string())?;
        let mut p = state.plugins.lock().map_err(|_| "plugins lock poisoned".to_string())?;
        plugins::set_setting(&mut p, id, k, val)
    })
}

#[no_mangle]
pub extern "C" fn homp_plugin_message_actions(msg_json: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let msg = plugins::message_from_json(c_str_opt(msg_json).ok_or_else(|| "missing msg_json".to_string())?)?;
        let p = state.plugins.lock().map_err(|_| "plugins lock poisoned".to_string())?;
        Ok(plugins::message_actions(&p, &msg))
    })
}

#[no_mangle]
pub extern "C" fn homp_plugin_run_message_action(
    plugin_id: *const c_char,
    action_id: *const c_char,
    msg_json: *const c_char,
) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let pid = c_str_opt(plugin_id).ok_or_else(|| "missing plugin_id".to_string())?;
        let aid = c_str_opt(action_id).ok_or_else(|| "missing action_id".to_string())?;
        let mut msg = plugins::message_from_json(c_str_opt(msg_json).ok_or_else(|| "missing msg_json".to_string())?)?;
        let mut p = state.plugins.lock().map_err(|_| "plugins lock poisoned".to_string())?;
        plugins::run_message_action(&mut p, pid, aid, &mut msg)
    })
}

#[no_mangle]
pub extern "C" fn homp_theme_get_config() -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let p = state.plugins.lock().map_err(|_| "plugins lock poisoned".to_string())?;
        Ok(theme::config_json(&p.theme))
    })
}

#[no_mangle]
pub extern "C" fn homp_theme_apply_source(source: *const c_char, base: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let src = c_str_opt(source);
        let b = c_str_opt(base).unwrap_or("dark");
        let client = state.http.plain_client().clone();
        let data_dir = state.data_dir.clone();
        let (css, failed_import, persisted_source) = state
            .runtime
            .block_on(theme::load_source_css(&client, &data_dir, src))?;
        let mut p = state.plugins.lock().map_err(|_| "plugins lock poisoned".to_string())?;
        Ok(theme::apply_loaded_source(&mut p, &css, failed_import, persisted_source, b))
    })
}

#[no_mangle]
pub extern "C" fn homp_theme_apply_css(
    css: *const c_char,
    base: *const c_char,
    quick_css: *const c_char,
    source: *const c_char,
) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let raw_css = c_str_opt(css).unwrap_or("");
        let b = c_str_opt(base).unwrap_or("dark");
        let q = c_str_opt(quick_css);
        let src = c_str_opt(source);
        let mut p = state.plugins.lock().map_err(|_| "plugins lock poisoned".to_string())?;
        theme::apply_css(&mut p, raw_css, b, q, src)
    })
}

#[no_mangle]
pub extern "C" fn homp_theme_save_local(filename: *const c_char, css: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let name = c_str_opt(filename).ok_or_else(|| "missing filename".to_string())?;
        let raw = c_str_opt(css).ok_or_else(|| "missing css".to_string())?;
        theme::save_local(&state.data_dir, name, raw)
    })
}

#[no_mangle]
pub extern "C" fn homp_theme_list_local() -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        Ok(theme::list_local(&state.data_dir))
    })
}

#[no_mangle]
pub extern "C" fn homp_theme_delete_local(filename: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        let name = c_str_opt(filename).ok_or_else(|| "missing filename".to_string())?;
        theme::delete_local(&state.data_dir, name)
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn login_handoff_injects_wkwebview_shim_and_validates_caps() {
        let p = homp_login_handoff_js(
            CString::new("deadbeef1234").unwrap().as_ptr(),
            CString::new("__ans99").unwrap().as_ptr(),
            131072,
        );
        let s = unsafe { CStr::from_ptr(p) }.to_str().unwrap().to_string();
        homp_string_free(p);
        let v: Value = serde_json::from_str(&s).unwrap();
        assert_eq!(v["ok"], true);
        let js = v["js"].as_str().unwrap();
        assert!(js.contains("webkit.messageHandlers.hompLogin"));
        assert!(js.contains("deadbeef1234"));
        assert!(js.contains("__ans99"));
        assert!(!js.contains("__HOMPCORD_LOGIN_CAPABILITY__"));

        let bad = homp_login_handoff_js(
            CString::new("bad\"cap").unwrap().as_ptr(),
            CString::new("ans").unwrap().as_ptr(),
            131072,
        );
        let bs = unsafe { CStr::from_ptr(bad) }.to_str().unwrap().to_string();
        homp_string_free(bad);
        let bv: Value = serde_json::from_str(&bs).unwrap();
        assert_eq!(bv["ok"], false);
    }

    #[test]
    fn group_boundary_matches_desktop() {
        let first = 1u64 << 52;
        assert!(hc_within_message_group(first, first + (419_999u64 << 22)));
        assert!(!hc_within_message_group(first, first + (420_000u64 << 22)));
    }

    #[test]
    fn demo_and_plugins_load_all_32() {
        let dir = std::env::temp_dir().join(format!("homp-ffi-test-{}", std::process::id()));
        let d = CString::new(dir.to_string_lossy().as_bytes()).unwrap();
        let res = homp_init(d.as_ptr(), d.as_ptr(), std::ptr::null(), std::ptr::null());
        let s = unsafe { CStr::from_ptr(res) }.to_str().unwrap().to_string();
        homp_string_free(res);
        let v: Value = serde_json::from_str(&s).unwrap();
        assert_eq!(v["ok"], true);
        assert_eq!(v["plugins_count"], 32);

        let demo_res = homp_start_demo();
        homp_string_free(demo_res);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
