// Shared egui data for the desktop and iOS Nitro pages.
/// The hero's background (Discord's `linear-gradient(192.85deg, …)`).
const HERO: [(f32, Color32); 5] = [
    (0.4231, Color32::from_rgb(55, 54, 187)),
    (0.7274, Color32::from_rgb(70, 112, 232)),
    (0.8645, Color32::from_rgb(131, 119, 235)),
    (0.9878, Color32::from_rgb(231, 130, 241)),
    (1.2301, Color32::from_rgb(223, 144, 175)),
];

/// The two plans on sale.
#[derive(Clone, Copy, PartialEq)]
enum Tier {
    Basic,
    Nitro,
}

const TIERS: [Tier; 2] = [Tier::Basic, Tier::Nitro];

/// A plan's card: its gradient (left, right), Wumpus picture, wordmark and
/// its size, where the price sits, and what it lists (icon, text).
struct Card {
    from: Color32,
    to: Color32,
    art: &'static str,
    logo: &'static str,
    logo_size: egui::Vec2,
    price_top: f32,
    perks: &'static [(&'static str, &'static str)],
}

impl Tier {
    /// Discord web's checkout for it.
    fn checkout(self) -> &'static str {
        match self {
            Tier::Basic => "https://discord.com/store?checkout=nitro_basic",
            Tier::Nitro => "https://discord.com/store?checkout=nitro",
        }
    }

    fn card(self) -> Card {
        match self {
            Tier::Basic => Card {
                from: Color32::from_rgb(88, 101, 242),
                to: Color32::from_rgb(0, 124, 194),
                art: "https://discord.com/assets/dc589b1488adf4e7.svg",
                logo: LOGO_BASIC,
                logo_size: vec2(106.0, 40.0),
                price_top: 75.0,
                perks: &[("upload", "50MB uploads"), ("emoji", "Custom emoji anywhere"), ("super-reaction", "Unlimited Super Reactions"), ("nitro", "Special Nitro badge on your profile")],
            },
            Tier::Nitro => Card {
                from: Color32::from_rgb(133, 71, 198),
                to: Color32::from_rgb(171, 93, 138),
                art: "https://discord.com/assets/e958f5c07cd6f090.svg",
                logo: LOGO_NITRO,
                logo_size: vec2(98.0, 24.0),
                price_top: 56.0,
                perks: &[
                    ("upload", "1GB uploads"),
                    ("emoji", "Custom emoji anywhere"),
                    ("super-reaction", "Unlimited Super Reactions"),
                    ("screen", "HD video streaming"),
                    ("boost", "2 Server Boosts"),
                    ("profile", "Custom profiles and more!"),
                ],
            },
        }
    }
}

/// Gift Nitro: Discord web's Nitro page, where its gift flow starts.
const GIFT_URL: &str = "https://discord.com/store";

/// The plans' white wordmarks (drawn at half their size).
const LOGO_BASIC: &str = "https://discord.com/assets/8b472f9ec50bc47c.png";
const LOGO_NITRO: &str = "https://discord.com/assets/3638711ae67443ff.png";
