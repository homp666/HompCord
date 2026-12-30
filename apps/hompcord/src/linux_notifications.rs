//! Freedesktop notifications. Keep message data out of command lines and
//! logs. A bounded worker keeps a slow or absent session bus off the UI thread.
use glib::variant::ToVariant;
use gtk::{gio, glib};
use std::collections::HashMap;
use std::sync::{mpsc, OnceLock};

type Message = (String, String);
static QUEUE: OnceLock<mpsc::SyncSender<Message>> = OnceLock::new();

pub fn notify(n: crate::tray::Notification) {
    let queue = QUEUE.get_or_init(|| {
        let (tx, rx) = mpsc::sync_channel::<Message>(8);
        let result = std::thread::Builder::new().name("hompcord-notify".into()).spawn(move || {
            for (title, text) in rx {
                if let Err(e) = send(&title, &text) {
                    log::debug!("Desktop notification unavailable: {:?}", e.kind::<gio::IOErrorEnum>());
                }
            }
        });
        if let Err(e) = result {
            log::warn!("Cannot start desktop notifications: {e}");
        }
        tx
    });
    let _ = queue.try_send((n.title, n.text));
}

fn parameters(title: &str, text: &str) -> glib::Variant {
    let clean = |s: &str, max| s.chars().filter(|&c| c != '\0').take(max).collect::<String>();
    let body = glib::markup_escape_text(&clean(text, 400));
    let hints = HashMap::from([
        ("desktop-entry", "hompcord".to_variant()),
        ("suppress-sound", true.to_variant()),
        ("category", "im.received".to_variant()),
    ]);
    (
        "HompCord",
        0u32,
        "hompcord",
        clean(title, 120),
        body.as_str(),
        Vec::<String>::new(),
        hints,
        -1i32,
    )
        .to_variant()
}

fn send(title: &str, text: &str) -> Result<(), glib::Error> {
    let bus = gio::bus_get_sync(gio::BusType::Session, gio::Cancellable::NONE)?;
    bus.call_sync(
        Some("org.freedesktop.Notifications"),
        "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications",
        "Notify",
        Some(&parameters(title, text)),
        None,
        gio::DBusCallFlags::NONE,
        2000,
        gio::Cancellable::NONE,
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    #[test]
    fn notification_passes_plain_text_over_dbus() {
        let args = super::parameters("Chat\0", "<b>Hello</b> & Київ");
        assert_eq!(args.type_().as_str(), "(susssasa{sv}i)");
        assert_eq!(args.child_value(3).str(), Some("Chat"));
        assert_eq!(args.child_value(4).str(), Some("&lt;b&gt;Hello&lt;/b&gt; &amp; Київ"));
    }
}
