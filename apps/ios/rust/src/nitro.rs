// Keep the commercial URLs, plan contents and gradients identical to desktop.
use egui::{vec2, Color32};
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CString},
    sync::OnceLock,
};

include!("../../../hompcord/src/ui/nitro_catalog.rs");

fn packed(color: Color32) -> u32 {
    u32::from_be_bytes([0, color.r(), color.g(), color.b()])
}

fn catalog() -> Value {
    let plans = TIERS.map(|tier| {
        let card = tier.card();
        let basic = tier == Tier::Basic;
        json!({
            "id": if basic { "basic" } else { "nitro" },
            "name": if basic { "Nitro Basic" } else { "Nitro" },
            "from": packed(card.from), "to": packed(card.to),
            "checkout": tier.checkout(), "perks": card.perks,
            "art": card.art, "logo": card.logo, "logoWidth":card.logo_size.x,
            "logoHeight": card.logo_size.y, "priceTop":card.price_top,
        })
    });
    json!({
        "plans": plans, "gift": GIFT_URL,
        "hero": HERO.map(|(location,color)|json!({"location":location,"rgb":packed(color)}))
    })
}

#[no_mangle]
pub extern "C" fn hc_nitro_catalog() -> *const c_char {
    static JSON: OnceLock<CString> = OnceLock::new();
    JSON.get_or_init(|| CString::new(catalog().to_string()).unwrap_or_default())
        .as_ptr()
}

#[test]
fn checkout_only_opens_discord() {
    let catalog = catalog();
    assert_eq!(
        catalog["plans"][0]["checkout"],
        "https://discord.com/store?checkout=nitro_basic"
    );
    assert_eq!(
        catalog["plans"][1]["checkout"],
        "https://discord.com/store?checkout=nitro"
    );
    assert_eq!(catalog["gift"], "https://discord.com/store");
    assert_eq!(catalog["hero"].as_array().unwrap().len(), 5);
}
