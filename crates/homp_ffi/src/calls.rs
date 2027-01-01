// Mobile owner of the same DAVE / Opus / H.264 transports as the desktop.
// Gateway credentials stay in Rust. Never wait on the UI or transport callbacks.
use super::*;
use std::sync::atomic::{AtomicU64, Ordering};
use voice::{StreamEvent, VoiceEvent};

fn generation() -> u64 {
    static NEXT: AtomicU64 = AtomicU64::new(1);
    NEXT.fetch_add(1, Ordering::Relaxed)
}
fn id(v: &Value) -> Option<u64> {
    Id::from_value(v).map(|i| i.0).filter(|i| *i != 0)
}

#[derive(Default)]
pub(super) struct Calls {
    session: Option<String>,
    current: Option<Call>,
}
struct Call {
    tx: UnboundedSender<GatewayCommand>,
    generation: u64,
    user: u64,
    guild: Option<u64>,
    channel: u64,
    session: Option<String>,
    server: Option<(String, String)>,
    handle: Option<voice::VoiceHandle>,
    connected: bool,
    muted: bool,
    deaf: bool,
    suppressed: bool,
    ring: bool,
    stream: Option<Stream>,
}
struct Stream {
    generation: u64,
    key: String,
    source: Option<voice::ScreenSource>,
    rtc: Option<(u64, u64)>,
    server: Option<(String, String)>,
    watching: Option<voice::WatchHandle>,
    sharing: Option<voice::StreamHandle>,
    connected: bool,
}

impl Stream {
    fn observe(&mut self, name: &str, d: &Value) {
        if name == "STREAM_CREATE" {
            if let Some(server) = id(&d["rtc_server_id"]) {
                self.rtc = Some((server, id(&d["rtc_channel_id"]).unwrap_or(server)));
            }
        } else if name == "STREAM_SERVER_UPDATE" {
            self.server = credentials(d)
        }
    }
}
fn credentials(d: &Value) -> Option<(String, String)> {
    Some((d["token"].as_str()?.into(), d["endpoint"].as_str()?.into()))
}

fn media_event(state: &CoreState, kind: &str, channel: u64) {
    state
        .events
        .push(json!({"type":"media","state":kind,"channel":channel.to_string()}));
}

impl Call {
    fn send(&self, op: u8, data: Value) -> Result<(), String> {
        self.tx
            .send(GatewayCommand::Send(json!({"op":op,"d":data})))
            .map_err(|_| "Немає з’єднання з Discord".into())
    }
    fn voice_state(&self, leave: bool) -> Result<(), String> {
        self.send(4,json!({"guild_id":self.guild.map(|g|g.to_string()),
            "channel_id":(!leave).then(||self.channel.to_string()),"self_mute":self.muted||self.deaf,
            "self_deaf":self.deaf,"self_video":false}))
    }
    fn controls(&self) {
        if let Some(h) = &self.handle {
            h.set_self_mute(self.muted || self.suppressed);
            h.set_self_deaf(self.deaf);
        }
    }
    fn key(&self, user: u64) -> String {
        match self.guild {
            Some(g) => format!("guild:{g}:{}:{user}", self.channel),
            None => format!("call:{}:{user}", self.channel),
        }
    }
    fn stop_stream(&mut self) {
        if let Some(s) = self.stream.take() {
            if s.source.is_some() {
                let _ = self.send(19, json!({"stream_key":s.key}));
            }
        }
    }
    fn connect(&mut self, state: &CoreState) {
        let Some(session_id) = self.session.clone() else {
            return;
        };
        let Some((token, endpoint)) = self.server.take() else {
            return;
        };
        if self.stream.is_some() {
            self.stop_stream();
            media_event(state, "stream-ended", self.channel);
        }
        self.connected = false;
        let gen = generation();
        self.generation = gen;
        timeout(state, gen, false);
        let cfg = voice::VoiceConfig {
            user_id: self.user,
            session_id,
            token,
            endpoint,
            server_id: self.guild.unwrap_or(self.channel),
            channel_id: self.channel,
        };
        self.handle.take();
        self.handle = Some(voice::VoiceHandle::connect(
            cfg,
            state.runtime.handle().clone(),
            move |event| {
                let status = match event {
                    VoiceEvent::Connected => true,
                    VoiceEvent::Disconnected { .. } => false,
                    _ => return,
                };
                if let Some(st) = CORE.get() {
                    st.runtime.spawn(async move {
                        let Ok(mut calls) = st.calls.lock() else {
                            return;
                        };
                        let Some(c) = calls.current.as_mut().filter(|c| c.generation == gen) else {
                            return;
                        };
                        if !status {
                            calls.finish(st, true, "failed");
                            return;
                        }
                        c.connected = true;
                        media_event(st, "connected", c.channel);
                        if std::mem::take(&mut c.ring) {
                            let channel = c.channel;
                            st.runtime.spawn(async move {
                                let base = format!("/channels/{channel}/call");
                                let can_ring = st
                                    .http
                                    .request(reqwest::Method::GET, &base, None)
                                    .await
                                    .is_ok_and(|v| v["ringable"] == true);
                                if !st.calls.lock().is_ok_and(|s| {
                                    s.current
                                        .as_ref()
                                        .is_some_and(|c| c.generation == gen && c.connected)
                                }) {
                                    return;
                                }
                                if !can_ring
                                    || st
                                        .http
                                        .request(
                                            reqwest::Method::POST,
                                            &format!("{base}/ring"),
                                            Some(json!({"recipients":null})),
                                        )
                                        .await
                                        .is_err()
                                {
                                    media_event(st, "ring-failed", channel);
                                }
                            });
                        }
                    });
                }
            },
        ));
        self.controls();
    }
    fn stream_dispatch(&mut self, st: &CoreState, name: &str, d: &Value) {
        let Some(key) = d["stream_key"].as_str() else {
            return;
        };
        let Some(s) = self.stream.as_ref().filter(|s| s.key == key) else {
            return;
        };
        if name == "STREAM_DELETE" {
            self.stream = None;
            media_event(st, "stream-ended", self.channel);
            return;
        }
        if name == "STREAM_CREATE" && s.source.is_some() {
            let _ = self.send(22, json!({"stream_key":key,"paused":false}));
        }
        let (Some(s), Some(session_id), Some(h)) = (
            self.stream.as_mut(),
            self.session.clone(),
            self.handle.as_ref(),
        ) else {
            return;
        };
        s.observe(name, d);
        let Some((rtc_server_id, rtc_channel_id)) = s.rtc else {
            return;
        };
        let Some((token, endpoint)) = s.server.take() else {
            return;
        };
        let cfg = voice::StreamConfig {
            user_id: self.user,
            session_id,
            token,
            endpoint,
            rtc_server_id,
            rtc_channel_id,
        };
        let gen = generation();
        s.generation = gen;
        s.connected = false;
        timeout(st, gen, true);
        let callback = move |event| {
            let ok = match event {
                StreamEvent::Connected => true,
                StreamEvent::Disconnected { .. } => false,
                _ => return,
            };
            if let Some(st) = CORE.get() {
                st.runtime.spawn(async move {
                    let Ok(mut calls) = st.calls.lock() else {
                        return;
                    };
                    let Some(c) = calls.current.as_mut() else {
                        return;
                    };
                    let Some(s) = c.stream.as_mut().filter(|s| s.generation == gen) else {
                        return;
                    };
                    if ok {
                        s.connected = true;
                        media_event(
                            st,
                            if s.source.is_some() {
                                "sharing"
                            } else {
                                "watching"
                            },
                            c.channel,
                        );
                    } else {
                        c.stop_stream();
                        media_event(st, "stream-failed", c.channel);
                    }
                });
            }
        };
        let rt = st.runtime.handle().clone();
        if let Some(src) = s.source.clone() {
            s.sharing = Some(h.start_stream(
                cfg,
                src,
                voice::StreamQuality {
                    max_height: 720,
                    fps: 15,
                },
                false,
                rt,
                || {},
                callback,
            ));
        } else {
            s.watching = Some(h.watch_stream(cfg, rt, || {}, callback));
        }
    }
}

fn timeout(st: &CoreState, gen: u64, stream: bool) {
    st.runtime.spawn(async move {
        tokio::time::sleep(Duration::from_secs(35)).await;
        let Some(st) = CORE.get() else { return };
        let Ok(mut calls) = st.calls.lock() else {
            return;
        };
        let Some(c) = calls.current.as_mut() else {
            return;
        };
        if stream {
            if c.stream
                .as_ref()
                .is_some_and(|s| s.generation == gen && !s.connected)
            {
                c.stop_stream();
                media_event(st, "stream-failed", c.channel);
            }
        } else if c.generation == gen && !c.connected {
            calls.finish(st, true, "failed");
        }
    });
}

impl Calls {
    fn finish(&mut self, st: &CoreState, send: bool, reason: &str) {
        if let Some(mut c) = self.current.take() {
            if send {
                c.stop_stream();
                let _ = c.voice_state(true);
            }
            media_event(st, reason, c.channel);
        }
    }
    pub(super) fn reset(&mut self, st: &CoreState) {
        self.finish(st, true, "ended");
        self.session = None;
    }
    pub(super) fn dispatch(&mut self, st: &CoreState, name: &str, d: &Value) {
        if name == "READY" {
            self.reset(st);
            self.session = d["session_id"].as_str().map(str::to_owned);
            return;
        }
        let Some(c) = self.current.as_mut() else {
            return;
        };
        match name {
            "VOICE_STATE_UPDATE" if id(&d["user_id"]) == Some(c.user) => {
                if let (Some(ours), Some(theirs)) = (&self.session, d["session_id"].as_str()) {
                    if ours != theirs {
                        if c.connected && id(&d["channel_id"]).is_some() {
                            self.finish(st, false, "ended");
                        }
                        return;
                    }
                }
                if id(&d["guild_id"]) != c.guild {
                    return;
                }
                if id(&d["channel_id"]) != Some(c.channel) {
                    if c.session.is_some() {
                        self.finish(st, true, "ended");
                    }
                    return;
                }
                c.session = d["session_id"].as_str().map(str::to_owned);
                c.suppressed = d["suppress"] == true || d["mute"] == true;
                c.controls();
                c.connect(st);
            }
            "VOICE_SERVER_UPDATE"
                if id(&d["guild_id"]) == c.guild
                    && (c.guild.is_some()
                        || id(&d["channel_id"]).is_none_or(|n| n == c.channel)) =>
            {
                c.server = credentials(d);
                c.connect(st);
            }
            "STREAM_CREATE" | "STREAM_SERVER_UPDATE" | "STREAM_DELETE" => {
                c.stream_dispatch(st, name, d)
            }
            "CALL_DELETE" if id(&d["channel_id"]) == Some(c.channel) => {
                self.finish(st, false, "ended")
            }
            _ => {}
        }
    }
}

#[no_mangle]
pub extern "C" fn homp_call(request: *const c_char) -> *mut c_char {
    run_ffi(|| {
        let st = core()?;
        let d: Value = serde_json::from_str(c_str_opt(request).unwrap_or(""))
            .map_err(|_| "Некоректна команда")?;
        let action = d["action"].as_str().unwrap_or("");
        let mut calls = st.calls.lock().map_err(|_| "Модуль зв’язку недоступний")?;
        if action == "leave" {
            calls.finish(st, true, "ended");
        } else if st.is_demo() {
            return Err("Для дзвінків потрібен вхід у Discord".into());
        } else if action == "join" {
            if calls.current.is_some() {
                return Err("Завершіть поточний дзвінок".into());
            }
            let user = st
                .me_id
                .lock()
                .ok()
                .and_then(|v| v.map(|n| n.0))
                .ok_or("Увійдіть у Discord")?;
            let channel = id(&d["channel"]).ok_or("Невідомий канал")?;
            let guild = id(&d["guild"]);
            let tx = st
                .gateway_tx
                .lock()
                .ok()
                .and_then(|v| v.clone())
                .ok_or("Discord недоступний")?;
            let gen = generation();
            let call = Call {
                tx,
                generation: gen,
                user,
                guild,
                channel,
                session: None,
                server: None,
                handle: None,
                connected: false,
                muted: false,
                deaf: false,
                suppressed: false,
                ring: guild.is_none() && d["ring"] == true,
                stream: None,
            };
            voice::set_user_agent(discord::fingerprint::user_agent());
            call.voice_state(false)?;
            calls.current = Some(call);
            timeout(st, gen, false);
        } else if action == "decline" {
            let channel = id(&d["channel"]).ok_or("Невідомий дзвінок")?;
            st.runtime.spawn(async move {
                let _ = st
                    .http
                    .request(
                        reqwest::Method::POST,
                        &format!("/channels/{channel}/call/stop-ringing"),
                        Some(json!({})),
                    )
                    .await;
            });
        } else {
            let c = calls.current.as_mut().ok_or("Дзвінок завершено")?;
            match action {
                "controls" => {
                    c.muted = d["mute"] == true;
                    c.deaf = d["deaf"] == true;
                    c.controls();
                    c.voice_state(false)?;
                }
                "stop" => c.stop_stream(),
                "watch" | "share" if c.connected && c.stream.is_none() => {
                    let (user, source) = if action == "watch" {
                        let user = id(&d["user"])
                            .filter(|v| *v != c.user)
                            .ok_or("Виберіть трансляцію")?;
                        c.send(20, json!({"stream_key":c.key(user)}))?;
                        (user, None)
                    } else {
                        let src = replay_source(&d).ok_or("Захоплення екрана недоступне")?;
                        c.send(18,json!({"type":if c.guild.is_some(){"guild"}else{"call"},"guild_id":c.guild.map(|g|g.to_string()),"channel_id":c.channel.to_string(),"preferred_region":null}))?;
                        (c.user, Some(src))
                    };
                    let gen = generation();
                    c.stream = Some(Stream {
                        generation: gen,
                        key: c.key(user),
                        source,
                        rtc: None,
                        server: None,
                        watching: None,
                        sharing: None,
                        connected: false,
                    });
                    timeout(st, gen, true);
                }
                _ => return Err("Перевірте з’єднання та завершіть поточну трансляцію".into()),
            }
        }
        Ok(json!({"ok":true}))
    })
}

#[cfg(target_os = "ios")]
fn replay_source(d: &Value) -> Option<voice::ScreenSource> {
    voice::replay_source(
        d["width"].as_u64()?.try_into().ok()?,
        d["height"].as_u64()?.try_into().ok()?,
    )
}
#[cfg(not(target_os = "ios"))]
fn replay_source(_: &Value) -> Option<voice::ScreenSource> {
    None
}

// Swift owns the pixel buffers for the duration of each synchronous call.
#[cfg(target_os = "ios")]
#[no_mangle]
pub unsafe extern "C" fn homp_replay_frame(
    data: *const u8,
    width: u32,
    height: u32,
    stride: usize,
    len: usize,
) {
    if !data.is_null() && len <= 3840 * 2160 * 4 {
        let _ = catch_unwind(|| {
            voice::submit_replay_frame(width, height, stride, std::slice::from_raw_parts(data, len))
        });
    }
}

#[no_mangle]
pub unsafe extern "C" fn homp_watch_frame(
    last: u64,
    output: *mut u8,
    capacity: usize,
    width: *mut u32,
    height: *mut u32,
) -> u64 {
    if output.is_null() || width.is_null() || height.is_null() {
        return 0;
    }
    catch_unwind(|| {
        let frame = CORE
            .get()?
            .calls
            .try_lock()
            .ok()?
            .current
            .as_ref()?
            .stream
            .as_ref()?
            .watching
            .as_ref()?
            .latest_frame()?;
        let len = (frame.width as usize)
            .checked_mul(frame.height as usize)?
            .checked_mul(4)?;
        if frame.seq == last || len != frame.rgba.len() || len > capacity {
            return None;
        }
        std::ptr::copy_nonoverlapping(frame.rgba.as_ptr(), output, len);
        *width = frame.width;
        *height = frame.height;
        Some(frame.seq)
    })
    .ok()
    .flatten()
    .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(guild: Option<u64>) -> (Call, tokio::sync::mpsc::UnboundedReceiver<GatewayCommand>) {
        let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
        (
            Call {
                tx,
                guild,
                user: 7,
                channel: 11,
                generation: generation(),
                session: None,
                server: None,
                handle: None,
                connected: false,
                muted: false,
                deaf: false,
                suppressed: false,
                ring: false,
                stream: None,
            },
            rx,
        )
    }

    fn stream() -> Stream {
        Stream {
            generation: generation(),
            key: "call:11:42".into(),
            source: None,
            rtc: None,
            server: None,
            watching: None,
            sharing: None,
            connected: false,
        }
    }

    #[test]
    fn dm_and_guild_use_distinct_stream_keys() {
        assert_eq!(fixture(None).0.key(42), "call:11:42");
        assert_eq!(fixture(Some(123)).0.key(42), "guild:123:11:42");
    }

    #[test]
    fn guild_join_deafen_and_hang_up() {
        let (mut call, mut rx) = fixture(Some(88));
        call.voice_state(false).unwrap();
        call.deaf = true;
        call.voice_state(false).unwrap();
        call.voice_state(true).unwrap();
        for (idx, muted) in [false, true, true].into_iter().enumerate() {
            let GatewayCommand::Send(msg) = rx.try_recv().unwrap() else {
                panic!()
            };
            assert_eq!(msg["op"], 4);
            let d = &msg["d"];
            assert_eq!(d["guild_id"], "88");
            assert_eq!(
                d["channel_id"],
                if idx == 2 { Value::Null } else { json!("11") }
            );
            assert_eq!(d["self_mute"], muted);
            assert_eq!(d["self_deaf"], muted);
            assert_eq!(d["self_video"], false);
        }
    }

    #[test]
    fn stream_setup_accepts_both_event_orders_and_fallback_channel() {
        for reversed in [false, true] {
            let mut s = stream();
            let create = ("STREAM_CREATE", json!({"rtc_server_id":"42"}));
            let update = (
                "STREAM_SERVER_UPDATE",
                json!({"token":"test","endpoint":"dummy.invalid"}),
            );
            let mut events = [create, update];
            if reversed {
                events.reverse()
            }
            s.observe(events[0].0, &events[0].1);
            assert!(s.rtc.is_none() || s.server.is_none());
            s.observe(events[1].0, &events[1].1);
            assert_eq!(s.rtc, Some((42, 42)));
            assert!(s.server.is_some());
            s.observe("STREAM_SERVER_UPDATE", &json!({"endpoint":null}));
            assert!(s.server.is_none());
            s.observe(
                "STREAM_CREATE",
                &json!({"rtc_server_id":42,"rtc_channel_id":"71"}),
            );
            assert_eq!(s.rtc, Some((42, 71)));
        }
    }

    #[test]
    fn leaving_a_viewer_does_not_delete_the_broadcast() {
        let (mut c, mut rx) = fixture(None);
        c.stream = Some(stream());
        c.stop_stream();
        assert!(c.stream.is_none());
        assert!(rx.try_recv().is_err());
    }
}
