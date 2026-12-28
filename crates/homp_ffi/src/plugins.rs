//! Declarative plugin serialization and hook helpers for `homp_ffi`.

use discord::model::{Id, LocalMeta, Message};
use homp_plugins::{ActionIcon, ActionOutcome, HompPlugins, SettingKind, SettingValue};
use serde_json::{json, Value};

pub fn list_plugins_json(plugins: &HompPlugins) -> Value {
    let entries: Vec<Value> = plugins
        .entries()
        .iter()
        .map(|e| {
            let settings: Vec<Value> = e
                .settings
                .defs()
                .iter()
                .map(|def| {
                    let value = e.settings.get(def.key);
                    let (kind, default_val, multiline, placeholder, min, max, options) = match &def.kind {
                        SettingKind::Bool { default } => ("bool", json!(default), false, "", None, None, Value::Null),
                        SettingKind::Text { default, multiline, placeholder } => {
                            ("text", json!(default), *multiline, *placeholder, None, None, Value::Null)
                        }
                        SettingKind::Number { default, min, max } => {
                            ("number", json!(default), false, "", Some(*min), Some(*max), Value::Null)
                        }
                        SettingKind::Select { default, options } => {
                            let opts: Vec<Value> = options
                                .iter()
                                .map(|(val, label)| json!({ "value": val, "label": label }))
                                .collect();
                            ("select", json!(default), false, "", None, None, Value::Array(opts))
                        }
                    };
                    let mut obj = json!({
                        "key": def.key,
                        "label": def.label,
                        "description": def.description,
                        "kind": kind,
                        "default": default_val,
                        "value": value,
                    });
                    if kind == "text" {
                        obj["multiline"] = json!(multiline);
                        obj["placeholder"] = json!(placeholder);
                    }
                    if let (Some(lo), Some(hi)) = (min, max) {
                        obj["min"] = json!(lo);
                        obj["max"] = json!(hi);
                    }
                    if !options.is_null() {
                        obj["options"] = options;
                    }
                    obj
                })
                .collect();

            json!({
                "id": e.meta.id,
                "name": e.meta.name,
                "description": e.meta.description,
                "authors": e.meta.authors,
                "vencord_equivalent": e.meta.vencord_equivalent,
                "default_enabled": e.meta.default_enabled,
                "enabled": e.enabled,
                "crashed": e.crashed,
                "settings": settings,
            })
        })
        .collect();

    json!({ "ok": true, "plugins": entries })
}

pub fn set_enabled(plugins: &mut HompPlugins, plugin_id: &str, enabled: bool) -> Result<Value, String> {
    let idx = plugins
        .entries()
        .iter()
        .position(|e| e.meta.id == plugin_id)
        .ok_or_else(|| format!("unknown plugin: {plugin_id}"))?;
    plugins.set_enabled(idx, enabled);
    Ok(list_plugins_json(plugins))
}

pub fn set_setting(plugins: &mut HompPlugins, plugin_id: &str, key: &str, value_json: &str) -> Result<Value, String> {
    let idx = plugins
        .entries()
        .iter()
        .position(|e| e.meta.id == plugin_id)
        .ok_or_else(|| format!("unknown plugin: {plugin_id}"))?;
    let val: SettingValue = serde_json::from_str(value_json).map_err(|e| format!("invalid setting value: {e}"))?;
    plugins.set_setting(idx, key, val);
    Ok(list_plugins_json(plugins))
}

pub fn message_to_json(msg: &Message) -> Value {
    let mut v = serde_json::to_value(msg).unwrap_or(Value::Null);
    if let Value::Object(ref mut map) = v {
        let deleted_style = match msg.meta.deleted_style {
            discord::model::DeletedStyle::Text => "text",
            discord::model::DeletedStyle::Overlay => "overlay",
        };
        let edits: Vec<Value> = msg
            .meta
            .edit_history
            .iter()
            .map(|e| json!({ "content": e.content, "timestamp": e.timestamp }))
            .collect();
        map.insert(
            "meta".into(),
            json!({
                "deleted": msg.meta.deleted,
                "deleted_style": deleted_style,
                "edit_history": edits,
                "edits_inline": msg.meta.edits_inline,
                "pending": msg.meta.pending,
                "failed": msg.meta.failed,
            }),
        );
    }
    v
}

pub fn message_from_json(msg_json: &str) -> Result<Message, String> {
    let v: Value = serde_json::from_str(msg_json).map_err(|e| format!("invalid message json: {e}"))?;
    let mut msg: Message = serde_json::from_value(v.clone()).map_err(|e| format!("invalid message shape: {e}"))?;
    if let Some(m) = v.get("meta") {
        let mut meta = LocalMeta::default();
        meta.deleted = m["deleted"].as_bool().unwrap_or(false);
        meta.edits_inline = m["edits_inline"].as_bool().unwrap_or(false);
        meta.pending = m["pending"].as_bool().unwrap_or(false);
        meta.failed = m["failed"].as_bool().unwrap_or(false);
        if m["deleted_style"].as_str() == Some("overlay") {
            meta.deleted_style = discord::model::DeletedStyle::Overlay;
        }
        if let Some(arr) = m["edit_history"].as_array() {
            meta.edit_history = arr
                .iter()
                .filter_map(|e| {
                    Some(discord::model::PastEdit {
                        content: e["content"].as_str()?.to_string(),
                        timestamp: e["timestamp"].as_str().map(String::from),
                    })
                })
                .collect();
        }
        msg.meta = meta;
    }
    Ok(msg)
}

pub fn message_actions(plugins: &HompPlugins, msg: &Message) -> Value {
    let actions: Vec<Value> = plugins
        .message_actions(msg)
        .into_iter()
        .filter_map(|(idx, action)| {
            let entry = plugins.entries().get(idx)?;
            let icon = match action.hover_bar {
                Some(ActionIcon::Translate) => Some("translate"),
                None => None,
            };
            Some(json!({
                "plugin_id": entry.meta.id,
                "action_id": action.id,
                "label": action.label,
                "danger": action.danger,
                "icon": icon,
            }))
        })
        .collect();
    json!({ "ok": true, "actions": actions })
}

pub fn run_message_action(plugins: &mut HompPlugins, plugin_id: &str, action_id: &str, msg: &mut Message) -> Result<Value, String> {
    let idx = plugins
        .entries()
        .iter()
        .position(|e| e.meta.id == plugin_id)
        .ok_or_else(|| format!("unknown plugin: {plugin_id}"))?;
    let outcome = plugins.run_message_action(idx, action_id, msg);
    let outcome_json = match outcome {
        ActionOutcome::Nothing => json!({ "kind": "nothing" }),
        ActionOutcome::RemoveMessage => json!({ "kind": "remove_message" }),
        ActionOutcome::OpenUrl(url) => json!({ "kind": "open_url", "url": url }),
        ActionOutcome::Translate { from, to, below } => {
            json!({ "kind": "translate", "from": from, "to": to, "below": below })
        }
    };
    Ok(json!({
        "ok": true,
        "outcome": outcome_json,
        "message": message_to_json(msg),
    }))
}

pub fn parse_id(raw: &str) -> Result<Id, String> {
    raw.trim()
        .parse::<u64>()
        .map(Id)
        .map_err(|_| format!("invalid snowflake id: {raw}"))
}
