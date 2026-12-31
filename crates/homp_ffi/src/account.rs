// Read-only summaries. Never forward payment sources, invoice data or gift codes.
use super::{core, run_ffi};
use discord::commerce::money;
use serde_json::{json, Value};
use std::ffi::c_char;

const PAGES: [&str; 5] = [
    "/store/published-listings/skus/978380684370378762/subscription-plans?revenue_surface=0",
    "/store/published-listings/skus/521847234246082599/subscription-plans?revenue_surface=0",
    "/users/@me/billing/subscriptions?sync_level=1&with_gift_subscription=true",
    "/users/@me/guilds/premium/subscription-slots",
    "/users/@me/entitlements/gifts",
];

fn summary(page: u32, rows: &[Value]) -> Value {
    match page {
        0 | 1 => {
            let monthly = rows
                .iter()
                .find(|p| p["interval"] == 1 && p["interval_count"] == 1);
            let price = monthly.and_then(|p| {
                let currency = p["currency"].as_str()?;
                let minor = p["price"].as_i64()?;
                (minor > 0
                    && currency.len() == 3
                    && currency.bytes().all(|b| b.is_ascii_alphabetic()))
                .then(|| money(minor, currency))
            });
            json!({"monthly":price})
        }
        2 => {
            let plans: Vec<_> = rows.iter().filter(|s| s["type"] == 1)
                .map(|s|json!({"status":s["status"].as_u64(),"end":s["current_period_end"].as_str()})).collect();
            json!({"plans":plans})
        }
        3 => {
            json!({"count":rows.len(),"used":rows.iter().filter(|s|s["premium_guild_subscription"].is_object()).count()})
        }
        _ => json!({"count":rows.len()}),
    }
}

#[no_mangle]
pub extern "C" fn homp_account_page(page: u32) -> *mut c_char {
    run_ffi(|| {
        let state = core()?;
        if state.is_demo()
            || state
                .me_id
                .lock()
                .map_err(|_| "Session unavailable")?
                .is_none()
        {
            return Err("Account not connected".into());
        }
        if page == 5 {
            let shop = state
                .runtime
                .block_on(state.http.collectibles_shop())
                .map_err(|_| "Shop unavailable")?;
            return Ok(json!({"ok":true,"summary":shop_summary(shop)}));
        }
        let path = PAGES.get(page as usize).ok_or("Unknown account page")?;
        let data = state
            .runtime
            .block_on(state.http.request(reqwest::Method::GET, path, None))
            .map_err(|_| "Discord account data unavailable")?;
        let rows = data.as_array().ok_or("Invalid response")?;
        Ok(json!({"ok":true,"summary":summary(page,rows)}))
    })
}

#[test]
fn account_views_are_limited_to_public_plan_details_and_totals() {
    let rows = [
        json!({"type":1,"status":1,"payment_source_id":"hidden","code":"hidden","premium_guild_subscription":{}}),
    ];
    for page in 0..5 {
        assert!(!summary(page, &rows).to_string().contains("hidden"));
    }
    assert_eq!(summary(3, &rows)["used"], 1);
    assert_eq!(summary(2, &rows)["plans"][0]["status"], 1);
    assert!(summary(1, &rows)["monthly"].is_null());
    let prices = [
        json!({"interval":2,"interval_count":1,"price":9000,"currency":"usd"}),
        json!({"interval":1,"interval_count":1,"price":999,"currency":"eur"}),
    ];
    assert_eq!(summary(0, &prices)["monthly"], "€9.99");
}

fn shop_summary(shop: discord::commerce::Shop) -> Value {
    let mut skus = std::collections::HashSet::new();
    let products: Vec<_> = shop.categories.iter().flat_map(|c| &c.products)
        .filter(|p|p.sku_id.0!=0 && skus.insert(p.sku_id)).map(|p| {
            let preview = p.preview().and_then(|(_, link)| {
                let url = url::Url::parse(&link).ok()?;
                (url.scheme()=="https" && matches!(url.host_str(),Some("cdn.discordapp.com"|"media.discordapp.net"))).then_some(link)
            });
            json!({"id":p.sku_id.to_string(),"name":p.name,"picture":preview,
                  "regular":p.regular_price().map(|m|m.display()), "nitro":p.nitro_price().map(|m|m.display())})
        }).collect();
    json!({"products":products})
}

#[test]
fn shop_deduplicates_products_and_only_loads_discord_images() {
    let shop = serde_json::from_value(json!({"categories":[{"products":[
        {"sku_id":"42","name":"A","items":[{"type":1,"thumbnail":"https://example.org/avatar"}]},
        {"sku_id":"42","name":"A"},{"sku_id":"43","name":"B","items":[{"type":0,"asset":"test"}]}
    ]}]}))
    .unwrap();
    let result = shop_summary(shop);
    assert_eq!(result["products"].as_array().unwrap().len(), 2);
    assert!(result["products"][0]["picture"].is_null());
    assert!(result["products"][1]["picture"]
        .as_str()
        .unwrap()
        .starts_with("https://cdn.discordapp.com/"));
}
