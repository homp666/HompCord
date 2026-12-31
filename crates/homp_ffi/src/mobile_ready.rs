// Match desktop Store's compact READY handling before handing the payload to Swift.
use discord::model::{channel_permissions, permissions, Id, PermissionOverwrite};
use serde_json::Value;
use std::collections::HashMap;

pub fn expand(data: &mut Value) {
    let Some(me) = Id::from_value(&data["user"]["id"]) else {
        return;
    };
    let Some(obj) = data.as_object_mut() else {
        return;
    };
    let users = obj.remove("users").unwrap_or_default();
    let indexed: HashMap<_, _> = users
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|user| Some((user["id"].as_str()?, user)))
        .collect();
    for dm in obj
        .get_mut("private_channels")
        .and_then(Value::as_array_mut)
        .into_iter()
        .flatten()
    {
        if dm["recipients"].as_array().is_some_and(|a| !a.is_empty()) {
            continue;
        }
        if let Some(ids) = dm["recipient_ids"].as_array() {
            dm["recipients"] = Value::Array(
                ids.iter()
                    .filter_map(|id| indexed.get(id.as_str()?).copied().cloned())
                    .collect(),
            );
        }
    }
    obj.insert("users".into(), users);
    let merged = obj.remove("merged_members").unwrap_or_default();
    if let Some(guilds) = obj.get_mut("guilds").and_then(Value::as_array_mut) {
        for (i, guild) in guilds.iter_mut().enumerate() {
            if let Some(members) = merged[i].as_array() {
                if let Some(member) = members.iter().find(|m| member_id(m) == Some(me)) {
                    let mut existing = guild["members"]
                        .take()
                        .as_array()
                        .cloned()
                        .unwrap_or_default();
                    existing.retain(|m| member_id(m) != Some(me));
                    existing.push(member.clone());
                    guild["members"] = Value::Array(existing);
                }
            }
            mark_visibility(guild, me);
        }
    }
}

fn member_id(member: &Value) -> Option<Id> {
    Id::from_value(&member["user_id"]).or_else(|| Id::from_value(&member["user"]["id"]))
}

pub fn mark_visibility(guild: &mut Value, me: Id) {
    let Some(gid) = Id::from_value(&guild["id"]) else {
        return;
    };
    let owner = Id::from_value(&guild["owner_id"])
        .or_else(|| Id::from_value(&guild["properties"]["owner_id"]))
        == Some(me);
    let membership = guild["members"]
        .as_array()
        .and_then(|ms| ms.iter().find(|m| member_id(m) == Some(me)));
    let roles = membership.and_then(|m| m["roles"].as_array());
    if !owner && roles.is_none() {
        return;
    }
    let mine: Vec<_> = roles
        .into_iter()
        .flatten()
        .filter_map(Id::from_value)
        .collect();
    for key in ["roles", "channels"] {
        if let Some(raw) = guild[key].as_str() {
            if let Ok(rows) = serde_json::from_str(raw) {
                guild[key] = rows
            }
        }
    }
    let Some(all) = guild["roles"].as_array() else {
        return;
    };
    if !owner && !all.iter().any(|r| Id::from_value(&r["id"]) == Some(gid)) {
        return;
    }
    let base = all
        .iter()
        .filter(|r| Id::from_value(&r["id"]).is_some_and(|id| id == gid || mine.contains(&id)))
        .filter_map(|r| r["permissions"].as_str()?.parse::<u64>().ok())
        .fold(0, |a, b| a | b);
    let Some(channels) = guild["channels"].as_array_mut() else {
        return;
    };
    for ch in channels {
        if !ch.is_object() {
            continue;
        }
        let overrides = match ch.get("permission_overwrites") {
            None | Some(Value::Null) => Vec::new(),
            Some(v) => match serde_json::from_value::<Vec<PermissionOverwrite>>(v.clone()) {
                Ok(list) => list,
                Err(_) => continue,
            },
        };
        let visible = owner
            || base & permissions::ADMINISTRATOR != 0
            || channel_permissions(base, gid, me, &mine, &overrides, true)
                & permissions::VIEW_CHANNEL
                != 0;
        ch["homp_visible"] = Value::Bool(visible);
    }
}

#[test]
fn compact_ready_hydrates_dms_and_applies_member_overrides_last() {
    use serde_json::json;
    let mut ready = json!({
        "user":{"id":"7"}, "users":[{"id":"9","username":"Guest"}],
        "private_channels":[{"recipient_ids":["9"]}],
        "guilds":[{"id":"1","roles":"[{\"id\":\"1\",\"permissions\":\"1024\"}]",
          "channels":[{"permission_overwrites":[
              {"id":"1","type":0,"deny":"1024"}, {"id":"5","type":0,"allow":"1024"}]},
              {"permission_overwrites":[{"id":"5","type":0,"allow":"1024"},{"id":"7","type":1,"deny":"1024"}]},
              {"permission_overwrites":[{"id":"1","type":0,"deny":"1024"}]}]}],
        "merged_members":[[{"user_id":"7","roles":["5"]}]]
    });
    expand(&mut ready);
    assert_eq!(
        ready["private_channels"][0]["recipients"][0]["username"],
        "Guest"
    );
    let channels = &ready["guilds"][0]["channels"];
    assert_eq!(channels[0]["homp_visible"], true);
    assert_eq!(channels[1]["homp_visible"], false);
    assert_eq!(channels[2]["homp_visible"], false);
}
