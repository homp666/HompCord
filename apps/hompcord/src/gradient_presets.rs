/// One of Discord's Nitro "Color" themes (Settings → Appearance).
pub struct GradientPreset {
    /// Discord's preset id (what the account's settings store).
    pub id: u32,
    pub name: &'static str,
    pub light: bool,
    pub angle: f32,
    /// (0xRRGGBB, stop %).
    pub stops: &'static [(u32, f32)],
}

/// Discord's gradient presets, in the order its picker shows them (colours,
/// stops and angles from Discord's own table).
pub const GRADIENT_PRESETS: &[GradientPreset] = &[
    GradientPreset { id: 0, name: "Mint Apple", light: true, angle: 180.0, stops: &[(0x56b69f, 6.15), (0x63bc61, 48.7), (0x9eca67, 93.07)] },
    GradientPreset { id: 1, name: "Citrus Sherbert", light: true, angle: 180.0, stops: &[(0xf3b336, 31.1), (0xee8558, 67.09)] },
    GradientPreset { id: 2, name: "Retro Raincloud", light: true, angle: 148.0, stops: &[(0x3a7ca1, 5.64), (0x7f7eb9, 26.38), (0x7f7eb9, 49.92), (0x3a7ca1, 73.12)] },
    GradientPreset { id: 3, name: "Hanami", light: true, angle: 38.0, stops: &[(0xefaab3, 3.56), (0xefd696, 35.49), (0xa6daa2, 68.78)] },
    GradientPreset { id: 4, name: "Sunrise", light: true, angle: 154.0, stops: &[(0x9f4175, 8.62), (0xc49064, 48.07), (0xa6953d, 76.04)] },
    GradientPreset { id: 5, name: "Cotton Candy", light: true, angle: 180.0, stops: &[(0xf4abb8, 8.5), (0xb1c2fc, 94.28)] },
    GradientPreset { id: 6, name: "LoFi Vibes", light: true, angle: 179.0, stops: &[(0xa4c0f7, 7.08), (0xa9e4e8, 34.94), (0xb0e2b8, 65.12), (0xcfdfa2, 96.23)] },
    GradientPreset { id: 7, name: "Desert Khaki", light: true, angle: 38.0, stops: &[(0xe7dbd0, 12.92), (0xdfd0b2, 32.92), (0xe0d6a3, 52.11)] },
    GradientPreset { id: 8, name: "Sunset", light: false, angle: 141.0, stops: &[(0x48288c, 27.57), (0xdb7f4b, 71.25)] },
    GradientPreset { id: 9, name: "Chroma Glow", light: false, angle: 128.0, stops: &[(0x0eb5bf, 3.94), (0x4c0ce0, 26.1), (0xa308a7, 39.82), (0x9a53ff, 56.89), (0x218be0, 76.45)] },
    GradientPreset { id: 10, name: "Forest", light: false, angle: 162.0, stops: &[(0x142215, 11.2), (0x2d4d39, 29.93), (0x454c32, 48.64), (0x5a7c58, 67.85), (0xa98e4b, 83.54)] },
    GradientPreset { id: 11, name: "Crimson Moon", light: false, angle: 64.0, stops: &[(0x950909, 16.17), (0x000000, 72.0)] },
    GradientPreset { id: 12, name: "Midnight Blurple", light: false, angle: 48.0, stops: &[(0x5348ca, 11.21), (0x140730, 61.92)] },
    GradientPreset { id: 13, name: "Mars", light: false, angle: 170.0, stops: &[(0x895240, 14.61), (0x8f4343, 74.62)] },
    GradientPreset { id: 14, name: "Dusk", light: false, angle: 180.0, stops: &[(0x665069, 12.84), (0x91a3d1, 85.99)] },
    GradientPreset { id: 15, name: "Under the Sea", light: false, angle: 179.0, stops: &[(0x647962, 1.91), (0x588575, 48.99), (0x6a8482, 96.35)] },
    GradientPreset { id: 17, name: "Retro Storm", light: false, angle: 148.0, stops: &[(0x3a7ca1, 5.64), (0x58579a, 26.38), (0x58579a, 49.92), (0x3a7ca1, 73.12)] },
    GradientPreset { id: 18, name: "Neon Nights", light: false, angle: 180.0, stops: &[(0x01a89e, 0.0), (0x7d60ba, 50.0), (0xb43898, 100.0)] },
    GradientPreset { id: 20, name: "Strawberry Lemonade", light: false, angle: 161.0, stops: &[(0xaf1a6c, 18.79), (0xc26b20, 49.76), (0xe7a525, 80.72)] },
    GradientPreset { id: 21, name: "Aurora", light: false, angle: 239.0, stops: &[(0x062053, 10.39), (0x191fbb, 26.87), (0x13929a, 48.31), (0x218573, 64.98), (0x051a81, 92.5)] },
    GradientPreset { id: 19, name: "Sepia", light: false, angle: 69.0, stops: &[(0x857664, 14.14), (0x5b4421, 60.35)] },
    GradientPreset { id: 22, name: "Blurple Twilight", light: false, angle: 47.0, stops: &[(0x2c3fe7, 11.18), (0x261d83, 64.54)] },
    GradientPreset { id: 16, name: "Memory Lane", light: true, angle: 180.0, stops: &[(0x7289da, 4.0), (0x4e5d94, 96.0)] },
    GradientPreset { id: 23, name: "Hexagon", light: false, angle: 135.0, stops: &[(0x4645ff, 0.0), (0xaf01f3, 33.33), (0xff6698, 66.67), (0xf89a03, 100.0)] },
];
