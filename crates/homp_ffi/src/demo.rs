//! Offline simulated Discord backend for trying HompCord on iOS without an account.
//! Emits standard Discord gateway events through the exact same plugin hooks and event queue.

use discord::model::{Id, Message, OutgoingMessage, ReactionEmoji, UserProfile};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};

pub const ME: u64 = 1000;
const MIRA: u64 = 1001;
const KAI: u64 = 1002;
const ZOE: u64 = 1003;
const BOT: u64 = 1004;
const SYSTEM: u64 = 1005;
const BLOCKED: u64 = 1007;

pub const G_HOUSE: u64 = 10;
const C_HOUSE_TEXT: u64 = 11;
pub const C_GENERAL: u64 = 12;
const C_HOMP_PLUGINS: u64 = 13;
const C_LINKS: u64 = 14;
const C_HOUSE_VOICE_CAT: u64 = 15;
const C_HANGOUT: u64 = 16;

pub const G_STUDIO: u64 = 20;
const C_STUDIO_CAT: u64 = 21;
const C_STUDIO_CHAT: u64 = 22;
const C_THEMES: u64 = 23;
const C_MOD_ONLY: u64 = 24;

const DM_MIRA: u64 = 30;
const DM_GROUP: u64 = 31;
const DM_KAI: u64 = 32;
const DM_SYSTEM: u64 = 33;

pub struct DemoState {
    next_id: AtomicU64,
    messages: HashMap<u64, Vec<Message>>,
    user_status: String,
    custom_text: Option<String>,
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(1_766_920_000_000)
}

fn iso_at(ms: u64) -> String {
    chrono::DateTime::from_timestamp_millis(ms as i64)
        .unwrap_or_default()
        .to_rfc3339()
}

fn user_json(id: u64) -> Value {
    let (username, global, bot, disc) = match id {
        ME => ("you", "You", false, "0001"),
        MIRA => ("mira", "Mira", false, "0004"),
        KAI => ("kai", "Kai", false, "0003"),
        ZOE => ("zoe", "Zoe", false, "0005"),
        BOT => ("homp-bot", "HompCord Bot", true, "0002"),
        SYSTEM => ("discord", "Discord", false, "0000"),
        BLOCKED => ("guest42", "Guest 42", false, "0001"),
        _ => ("someone", "Someone", false, "0"),
    };
    let tag = match id {
        ME | MIRA => Some((G_HOUSE, "HOME")),
        ZOE => Some((G_STUDIO, "ART")),
        _ => None,
    };
    let primary_guild = tag.map(|(g, t)| {
        json!({
            "identity_guild_id": g.to_string(),
            "identity_enabled": true,
            "tag": t,
            "badge": null
        })
    });
    json!({
        "id": id.to_string(),
        "username": username,
        "global_name": global,
        "avatar": null,
        "bot": bot,
        "discriminator": disc,
        "primary_guild": primary_guild,
        "system": id == SYSTEM,
        "public_flags": if id == BOT { 1 << 16 } else { 0 },
    })
}

fn roles_json(guild: u64) -> Value {
    let rows = match guild {
        G_HOUSE => vec![
            (17u64, "Hosts", 0xE8590C, 4, Some("✨")),
            (18u64, "Artists", 0xFEE75C, 3, Some("🎨")),
            (19u64, "Crew", 0xEB459E, 2, None),
            (40u64, "Bots", 0x57F287, 1, None),
        ],
        _ => vec![
            (25u64, "Hosts", 0xE8590C, 4, Some("✨")),
            (26u64, "Artists", 0xFEE75C, 3, Some("🎨")),
            (27u64, "Crew", 0xEB459E, 2, None),
            (41u64, "Bots", 0x57F287, 1, None),
        ],
    };
    let mut roles = vec![json!({
        "id": guild.to_string(),
        "name": "@everyone",
        "permissions": "3072",
        "position": 0
    })];
    for (id, name, color, pos, emoji) in rows {
        roles.push(json!({
            "id": id.to_string(),
            "name": name,
            "color": color,
            "position": pos,
            "permissions": "0",
            "unicode_emoji": emoji
        }));
    }
    Value::Array(roles)
}

fn member_role_ids(author: u64, guild: u64) -> Vec<String> {
    let r = match (guild, author) {
        (G_HOUSE, MIRA) => Some(17u64),
        (G_HOUSE, KAI) => Some(18u64),
        (G_HOUSE, ZOE) => Some(19u64),
        (G_HOUSE, BOT) => Some(40u64),
        (G_STUDIO, MIRA) => Some(25u64),
        (G_STUDIO, KAI) => Some(26u64),
        (G_STUDIO, ZOE) => Some(27u64),
        (G_STUDIO, BOT) => Some(41u64),
        _ => None,
    };
    r.into_iter().map(|id| id.to_string()).collect()
}

pub fn guild_of(channel: u64) -> Option<u64> {
    match channel {
        11..=16 => Some(G_HOUSE),
        21..=24 => Some(G_STUDIO),
        _ => None,
    }
}

fn make_msg(
    id: u64,
    channel: u64,
    author: u64,
    content: &str,
    ms: u64,
    pinned: bool,
    reactions: Value,
    embeds: Value,
    reply_to: Option<&Message>,
) -> Message {
    let guild = guild_of(channel);
    let mut obj = json!({
        "id": id.to_string(),
        "channel_id": channel.to_string(),
        "guild_id": guild.map(|g| g.to_string()),
        "author": user_json(author),
        "content": content,
        "timestamp": iso_at(ms),
        "attachments": [],
        "embeds": embeds,
        "mentions": if content.contains("<@1000>") { json!([user_json(ME)]) } else { json!([]) },
        "mention_roles": [],
        "mention_everyone": content.contains("@everyone"),
        "type": if reply_to.is_some() { 19 } else { 0 },
        "pinned": pinned,
        "reactions": reactions,
        "sticker_items": [],
        "components": [],
        "flags": 0,
    });
    if let Some(g) = guild {
        obj["member"] = json!({ "roles": member_role_ids(author, g) });
    }
    if let Some(r) = reply_to {
        obj["message_reference"] = json!({
            "type": 0,
            "channel_id": channel.to_string(),
            "guild_id": guild.map(|g| g.to_string()),
            "message_id": r.id.to_string(),
        });
        obj["referenced_message"] = serde_json::to_value(r).unwrap_or(Value::Null);
    }
    serde_json::from_value(obj).expect("valid demo message")
}

impl DemoState {
    pub fn new() -> Self {
        let base_ms = now_ms().saturating_sub(3600_000);
        let mut messages: HashMap<u64, Vec<Message>> = HashMap::new();
        let mut seq: u64 = 1;
        let mut id_at = |offset_s: u64| {
            let ms = base_ms + offset_s * 1000;
            let raw = Id::from_timestamp_ms(ms).0 | (seq & 0xFFF);
            seq += 1;
            (raw, ms)
        };

        // #general
        let (i1, t1) = id_at(10);
        let m1 = make_msg(
            i1,
            C_GENERAL,
            MIRA,
            "Welcome to **HompCord** for iOS! Everything here runs in demo mode using the shared Rust core (`discord` + `homp_plugins`).",
            t1,
            true,
            json!([
                { "count": 5, "me": false, "emoji": { "id": null, "name": "✨" } },
                { "count": 2, "me": true, "emoji": { "id": null, "name": "👍" } }
            ]),
            json!([]),
            None,
        );
        let (i2, t2) = id_at(60);
        let m2 = make_msg(
            i2,
            C_GENERAL,
            KAI,
            "Try editing or deleting messages with `MessageLogger` enabled, or mention `<@1000>` — Markdown **bold**, *italic*, ~~strike~~, `code` and ||spoilers|| all work.",
            t2,
            false,
            json!([{ "count": 3, "me": false, "emoji": { "id": null, "name": "🔥" } }]),
            json!([]),
            Some(&m1),
        );
        let (i3, t3) = id_at(120);
        let m3 = make_msg(
            i3,
            C_GENERAL,
            BLOCKED,
            "Message from a blocked user (hidden automatically when NoBlockedMessages is enabled).",
            t3,
            false,
            json!([]),
            json!([]),
            None,
        );
        let (i4, t4) = id_at(190);
        let m4 = make_msg(
            i4,
            C_GENERAL,
            BOT,
            "Hi! Type `ping` here and I'll reply. All 32 **HompPlugins** hooks are live on this chat.",
            t4,
            false,
            json!([]),
            json!([]),
            None,
        );
        let mut general = vec![m1, m2, m3, m4];
        // Match the desktop demo conversation without using any account data.
        for (offset, author, content) in [
            (195, MIRA, "**Studio night**\nWe’re picking a theme for **Homp House** tonight.\n• Meet in Hangout at 8\n• Bring a colour combo from Themes\n• Star a favourite in HompCord Plugins"),
            (205, ZOE, "Midnight blue with coral highlights. I’ve got the cover ready."),
            (215, KAI, "Just pinned my first plugin. Does that switch it on?"),
            (225, MIRA, "No, the star just keeps it at the top ✨"),
        ] {
            let (id, timestamp) = id_at(offset);
            general.push(make_msg(id, C_GENERAL, author, content, timestamp, false, json!([]), json!([]), None));
        }
        messages.insert(C_GENERAL, general);

        // #homp-plugins
        let (p1, pt1) = id_at(240);
        let mp1 = make_msg(
            p1,
            C_HOMP_PLUGINS,
            MIRA,
            "Open the **Plugins** tab to toggle any of the 32 built-in plugins, star favorites, and configure declarative settings.",
            pt1,
            true,
            json!([{ "count": 4, "me": true, "emoji": { "id": null, "name": "🧩" } }]),
            json!([]),
            None,
        );
        let (p2, pt2) = id_at(300);
        let mp2 = make_msg(
            p2,
            C_HOMP_PLUGINS,
            ZOE,
            "Tip: try pasting a link with tracking params like https://example.com/post?utm_source=test&ref=abc — `ClearUrls` strips them before sending.",
            pt2,
            false,
            json!([]),
            json!([]),
            None,
        );
        messages.insert(C_HOMP_PLUGINS, vec![mp1, mp2]);

        // #links
        let (l1, lt1) = id_at(360);
        let ml1 = make_msg(
            l1,
            C_LINKS,
            KAI,
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            lt1,
            false,
            json!([]),
            json!([{
                "type": "video",
                "url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
                "color": 0xFF0000,
                "provider": { "name": "YouTube", "url": "https://www.youtube.com" },
                "author": { "name": "Rick Astley", "url": "https://www.youtube.com/@RickAstleyYT" },
                "title": "Rick Astley - Never Gonna Give You Up (Official Video)",
                "description": "Tap Play to open in the allowlisted WKWebView embed player.",
                "thumbnail": { "url": "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg", "width": 480, "height": 360 },
                "video": { "url": "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ", "width": 1280, "height": 720 }
            }]),
            None,
        );
        messages.insert(C_LINKS, vec![ml1]);

        // #studio-chat
        let (s1, st1) = id_at(420);
        let ms1 = make_msg(
            s1,
            C_STUDIO_CHAT,
            ZOE,
            "studio night starts at 21:00 — bring your custom CSS themes!",
            st1,
            false,
            json!([
                { "count": 2, "me": false, "emoji": { "id": null, "name": "✨" } },
                { "count": 1, "me": false, "emoji": { "id": null, "name": "🎉" } }
            ]),
            json!([]),
            None,
        );
        messages.insert(C_STUDIO_CHAT, vec![ms1]);

        // #themes
        let (th1, tht1) = id_at(480);
        let mth1 = make_msg(
            th1,
            C_THEMES,
            MIRA,
            "In **Themes & Settings**, switch base appearance (`dark`, `ash`, `onyx`), import a `.css` file, paste QuickCSS, or load an `https://` BetterDiscord theme (2 MB max).",
            tht1,
            true,
            json!([]),
            json!([]),
            None,
        );
        messages.insert(C_THEMES, vec![mth1]);

        // DM Mira
        let (d1, dt1) = id_at(540);
        let md1 = make_msg(
            d1,
            DM_MIRA,
            MIRA,
            "Hey! When you sign in with a real account, login runs inside an ephemeral `WKWebView` and your token stays in iOS **Keychain**.",
            dt1,
            false,
            json!([]),
            json!([]),
            None,
        );
        messages.insert(DM_MIRA, vec![md1]);

        // DM Kai
        let (dk1, dkt1) = id_at(600);
        messages.insert(
            DM_KAI,
            vec![make_msg(
                dk1,
                DM_KAI,
                KAI,
                "How's the iOS port feeling?",
                dkt1,
                false,
                json!([]),
                json!([]),
                None,
            )],
        );

        // DM Group
        let (dg1, dgt1) = id_at(660);
        messages.insert(
            DM_GROUP,
            vec![make_msg(
                dg1,
                DM_GROUP,
                ZOE,
                "Weekend theme jam is on!",
                dgt1,
                false,
                json!([]),
                json!([]),
                None,
            )],
        );

        // DM System
        let (ds1, dst1) = id_at(700);
        messages.insert(
            DM_SYSTEM,
            vec![make_msg(
                ds1,
                DM_SYSTEM,
                SYSTEM,
                "Demo notification channel. No network requests are made to Discord in demo mode.",
                dst1,
                false,
                json!([]),
                json!([]),
                None,
            )],
        );

        Self {
            next_id: AtomicU64::new(seq + 100),
            messages,
            user_status: "online".into(),
            custom_text: Some("Testing HompCord iOS".into()),
        }
    }

    pub fn next_snowflake(&self) -> Id {
        let n = self.next_id.fetch_add(1, Ordering::Relaxed) & 0xFFF;
        Id(Id::from_timestamp_ms(now_ms()).0 | n)
    }

    pub fn ready_payload(&self) -> Value {
        json!({
            "user": user_json(ME),
            "users": [user_json(ME), user_json(MIRA), user_json(KAI), user_json(ZOE), user_json(BOT), user_json(SYSTEM), user_json(BLOCKED)],
            "relationships": [
                { "id": MIRA.to_string(), "type": 1, "user": user_json(MIRA) },
                { "id": KAI.to_string(), "type": 1, "user": user_json(KAI) },
                { "id": ZOE.to_string(), "type": 1, "user": user_json(ZOE) },
                { "id": BLOCKED.to_string(), "type": 2, "user": user_json(BLOCKED) }
            ],
            "presences": [
                { "user": { "id": MIRA.to_string() }, "status": "online", "activities": [{ "type": 4, "name": "Custom Status", "state": "Designing themes" }] },
                { "user": { "id": KAI.to_string() }, "status": "idle", "activities": [{ "type": 0, "name": "HompCord" }] },
                { "user": { "id": ZOE.to_string() }, "status": "dnd", "activities": [] },
                { "user": { "id": BOT.to_string() }, "status": "online", "activities": [] }
            ],
            "sessions": [{
                "session_id": "all",
                "status": self.user_status,
                "activities": self.custom_text.as_ref().map(|t| json!([{ "type": 4, "name": "Custom Status", "state": t }])).unwrap_or_else(|| json!([]))
            }],
            "private_channels": [
                { "id": DM_MIRA.to_string(), "type": 1, "recipients": [user_json(MIRA)], "last_message_id": "0" },
                { "id": DM_GROUP.to_string(), "type": 3, "name": "Theme Jam", "recipients": [user_json(MIRA), user_json(ZOE)], "last_message_id": "0" },
                { "id": DM_KAI.to_string(), "type": 1, "recipients": [user_json(KAI)], "last_message_id": "0" },
                { "id": DM_SYSTEM.to_string(), "type": 1, "recipients": [user_json(SYSTEM)], "last_message_id": "0" }
            ],
            "guilds": [
                {
                    "id": G_HOUSE.to_string(),
                    "name": "Homp House",
                    "owner_id": MIRA.to_string(),
                    "member_count": 1024,
                    "roles": roles_json(G_HOUSE),
                    "members": [
                        { "user": user_json(ME), "roles": [] },
                        { "user": user_json(MIRA), "roles": ["17"] },
                        { "user": user_json(KAI), "roles": ["18"] },
                        { "user": user_json(ZOE), "roles": ["19"] },
                        { "user": user_json(BOT), "roles": ["40"] }
                    ],
                    "channels": [
                        { "id": C_HOUSE_TEXT.to_string(), "type": 4, "name": "Text Channels", "position": 0 },
                        { "id": C_GENERAL.to_string(), "type": 0, "name": "general", "parent_id": C_HOUSE_TEXT.to_string(), "position": 0, "topic": "HompCord iOS demo chat" },
                        { "id": C_HOMP_PLUGINS.to_string(), "type": 0, "name": "homp-plugins", "parent_id": C_HOUSE_TEXT.to_string(), "position": 1, "topic": "All 32 built-in plugins" },
                        { "id": C_LINKS.to_string(), "type": 0, "name": "links", "parent_id": C_HOUSE_TEXT.to_string(), "position": 2, "topic": "Embeds & links" },
                        { "id": C_HOUSE_VOICE_CAT.to_string(), "type": 4, "name": "Voice Channels", "position": 1 },
                        { "id": C_HANGOUT.to_string(), "type": 2, "name": "Hangout", "parent_id": C_HOUSE_VOICE_CAT.to_string(), "position": 0 }
                    ]
                },
                {
                    "id": G_STUDIO.to_string(),
                    "name": "Night Studio",
                    "owner_id": ZOE.to_string(),
                    "member_count": 256,
                    "roles": roles_json(G_STUDIO),
                    "members": [
                        { "user": user_json(ME), "roles": [] },
                        { "user": user_json(MIRA), "roles": ["25"] },
                        { "user": user_json(ZOE), "roles": ["27"] }
                    ],
                    "channels": [
                        { "id": C_STUDIO_CAT.to_string(), "type": 4, "name": "Studio", "position": 0 },
                        { "id": C_STUDIO_CHAT.to_string(), "type": 0, "name": "studio-chat", "parent_id": C_STUDIO_CAT.to_string(), "position": 0, "topic": "Late-night tinkering" },
                        { "id": C_THEMES.to_string(), "type": 0, "name": "themes", "parent_id": C_STUDIO_CAT.to_string(), "position": 1, "topic": "Vencord & BetterDiscord CSS" },
                        { "id": C_MOD_ONLY.to_string(), "type": 0, "name": "mod-only", "parent_id": C_STUDIO_CAT.to_string(), "position": 2, "permission_overwrites": [{ "id": G_STUDIO.to_string(), "type": 0, "allow": "0", "deny": "1024" }] }
                    ]
                }
            ]
        })
    }

    pub fn messages(&self, channel: Id) -> Vec<Message> {
        let mut list = self.messages.get(&channel.0).cloned().unwrap_or_default();
        list.reverse(); // Discord REST returns newest-first
        list
    }

    pub fn pins(&self, channel: Id) -> Vec<Message> {
        self.messages
            .get(&channel.0)
            .into_iter()
            .flatten()
            .filter(|m| m.pinned)
            .cloned()
            .rev()
            .collect()
    }

    pub fn search(&self, guild: Option<Id>, channel: Option<Id>, query: &str) -> Vec<Message> {
        let q = query.trim().to_ascii_lowercase();
        let mut out = Vec::new();
        for (&ch, list) in &self.messages {
            if let Some(target_ch) = channel {
                if ch != target_ch.0 {
                    continue;
                }
            } else if let Some(target_g) = guild {
                if guild_of(ch) != Some(target_g.0) {
                    continue;
                }
            } else if guild_of(ch).is_some() {
                continue;
            }
            for m in list {
                if q.is_empty() || m.content.to_ascii_lowercase().contains(&q) {
                    out.push(m.clone());
                }
            }
        }
        out.sort_by_key(|m| std::cmp::Reverse(m.id));
        out.truncate(25);
        out
    }

    pub fn send_message(&mut self, outgoing: &OutgoingMessage) -> (Message, Option<Message>) {
        let id = self.next_snowflake();
        let ms = now_ms();
        let reply_to = outgoing
            .message_reference
            .as_ref()
            .and_then(|r| {
                self.messages
                    .get(&outgoing.channel_id.0)?
                    .iter()
                    .find(|m| m.id == r.message_id)
                    .cloned()
            });
        let msg = make_msg(
            id.0,
            outgoing.channel_id.0,
            ME,
            &outgoing.content,
            ms,
            false,
            json!([]),
            json!([]),
            reply_to.as_ref(),
        );
        self.messages
            .entry(outgoing.channel_id.0)
            .or_default()
            .push(msg.clone());

        let bot_reply = if outgoing.content.trim().eq_ignore_ascii_case("ping") {
            let bid = self.next_snowflake();
            let reply = make_msg(
                bid.0,
                outgoing.channel_id.0,
                BOT,
                "pong! (HompCord iOS demo core is responsive.)",
                now_ms() + 1,
                false,
                json!([]),
                json!([]),
                Some(&msg),
            );
            self.messages
                .entry(outgoing.channel_id.0)
                .or_default()
                .push(reply.clone());
            Some(reply)
        } else {
            None
        };
        (msg, bot_reply)
    }

    pub fn edit_message(&mut self, channel: Id, message_id: Id, content: &str) -> Result<(Message, Message), String> {
        let list = self
            .messages
            .get_mut(&channel.0)
            .ok_or_else(|| "Channel not found".to_string())?;
        let msg = list
            .iter_mut()
            .find(|m| m.id == message_id)
            .ok_or_else(|| "Message not found".to_string())?;
        let old = msg.clone();
        msg.content = content.to_string();
        msg.edited_timestamp = Some(iso_at(now_ms()));
        Ok((old, msg.clone()))
    }

    pub fn delete_message(&mut self, channel: Id, message_id: Id) -> Option<Message> {
        let list = self.messages.get_mut(&channel.0)?;
        let pos = list.iter().position(|m| m.id == message_id)?;
        Some(list.remove(pos))
    }

    pub fn set_pinned(&mut self, channel: Id, message_id: Id, pinned: bool) -> Option<Message> {
        let msg = self
            .messages
            .get_mut(&channel.0)?
            .iter_mut()
            .find(|m| m.id == message_id)?;
        msg.pinned = pinned;
        Some(msg.clone())
    }

    pub fn toggle_reaction(&mut self, channel: Id, message_id: Id, emoji: &ReactionEmoji, add: bool) -> Option<Message> {
        let msg = self
            .messages
            .get_mut(&channel.0)?
            .iter_mut()
            .find(|m| m.id == message_id)?;
        if let Some(pos) = msg.reactions.iter().position(|r| r.emoji.same(emoji)) {
            let r = &mut msg.reactions[pos];
            if add && !r.me {
                r.me = true;
                r.count += 1;
            } else if !add && r.me {
                r.me = false;
                r.count = r.count.saturating_sub(1);
                if r.count == 0 {
                    msg.reactions.remove(pos);
                }
            }
        } else if add {
            msg.reactions.push(discord::model::Reaction {
                count: 1,
                me: true,
                emoji: emoji.clone(),
                ..Default::default()
            });
        }
        Some(msg.clone())
    }

    pub fn set_presence(&mut self, status: &str, custom_text: Option<String>) {
        self.user_status = status.to_string();
        self.custom_text = custom_text;
    }

    pub fn user_profile(&self, user_id: Id, guild: Option<Id>) -> UserProfile {
        let (bio, pronouns, accent) = match user_id.0 {
            ME => ("Trying out **HompCord** on iOS ✨", "they/them", 0x5865F2u32),
            MIRA => ("I design posters & themes for **Homp House**.", "she/her", 0xE8590C),
            KAI => ("Sketches, climbing and cold brew.", "he/him", 0xFEE75C),
            ZOE => ("Late-night studio nights & CSS themes.", "they/them", 0xEB459E),
            BOT => ("I reply to `ping` inside demo mode.", "", 0x57F287),
            _ => ("", "", 0x5865F2),
        };
        let roles = guild
            .map(|g| member_role_ids(user_id.0, g.0))
            .unwrap_or_default();
        let v = json!({
            "user": user_json(user_id.0),
            "user_profile": {
                "bio": bio,
                "pronouns": pronouns,
                "accent_color": accent
            },
            "guild_member": guild.map(|_| json!({ "roles": roles })),
            "badges": [],
            "mutual_guilds": [
                { "id": G_HOUSE.to_string() },
                { "id": G_STUDIO.to_string() }
            ],
        });
        serde_json::from_value(v).unwrap_or_default()
    }

    pub fn open_dm(&self, user_id: Id) -> Value {
        let dm_id = match user_id.0 {
            MIRA => DM_MIRA,
            KAI => DM_KAI,
            SYSTEM => DM_SYSTEM,
            _ => DM_MIRA,
        };
        json!({
            "id": dm_id.to_string(),
            "type": 1,
            "recipients": [user_json(user_id.0)]
        })
    }
}
