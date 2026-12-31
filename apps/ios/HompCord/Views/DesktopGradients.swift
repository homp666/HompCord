// Mirrors GRADIENT_PRESETS in apps/hompcord/src/style.rs, including nonuniform stops.
struct DesktopGradient: Codable {
    struct Stop: Codable {
        let rgb: UInt32
        let location: Double
    }
    let name: String
    let angle: Double
    let stops: [Stop]
    static let all: [DesktopGradient] = [
        .init(name: "Mint Apple", angle: 180.0, stops: [.init(rgb: 0x56b69f, location: 0.06150), .init(rgb: 0x63bc61, location: 0.48700), .init(rgb: 0x9eca67, location: 0.93070)]),
        .init(name: "Citrus Sherbert", angle: 180.0, stops: [.init(rgb: 0xf3b336, location: 0.31100), .init(rgb: 0xee8558, location: 0.67090)]),
        .init(name: "Retro Raincloud", angle: 148.0, stops: [.init(rgb: 0x3a7ca1, location: 0.05640), .init(rgb: 0x7f7eb9, location: 0.26380), .init(rgb: 0x7f7eb9, location: 0.49920), .init(rgb: 0x3a7ca1, location: 0.73120)]),
        .init(name: "Hanami", angle: 38.0, stops: [.init(rgb: 0xefaab3, location: 0.03560), .init(rgb: 0xefd696, location: 0.35490), .init(rgb: 0xa6daa2, location: 0.68780)]),
        .init(name: "Sunrise", angle: 154.0, stops: [.init(rgb: 0x9f4175, location: 0.08620), .init(rgb: 0xc49064, location: 0.48070), .init(rgb: 0xa6953d, location: 0.76040)]),
        .init(name: "Cotton Candy", angle: 180.0, stops: [.init(rgb: 0xf4abb8, location: 0.08500), .init(rgb: 0xb1c2fc, location: 0.94280)]),
        .init(name: "LoFi Vibes", angle: 179.0, stops: [.init(rgb: 0xa4c0f7, location: 0.07080), .init(rgb: 0xa9e4e8, location: 0.34940), .init(rgb: 0xb0e2b8, location: 0.65120), .init(rgb: 0xcfdfa2, location: 0.96230)]),
        .init(name: "Desert Khaki", angle: 38.0, stops: [.init(rgb: 0xe7dbd0, location: 0.12920), .init(rgb: 0xdfd0b2, location: 0.32920), .init(rgb: 0xe0d6a3, location: 0.52110)]),
        .init(name: "Sunset", angle: 141.0, stops: [.init(rgb: 0x48288c, location: 0.27570), .init(rgb: 0xdb7f4b, location: 0.71250)]),
        .init(name: "Chroma Glow", angle: 128.0, stops: [.init(rgb: 0x0eb5bf, location: 0.03940), .init(rgb: 0x4c0ce0, location: 0.26100), .init(rgb: 0xa308a7, location: 0.39820), .init(rgb: 0x9a53ff, location: 0.56890), .init(rgb: 0x218be0, location: 0.76450)]),
        .init(name: "Forest", angle: 162.0, stops: [.init(rgb: 0x142215, location: 0.11200), .init(rgb: 0x2d4d39, location: 0.29930), .init(rgb: 0x454c32, location: 0.48640), .init(rgb: 0x5a7c58, location: 0.67850), .init(rgb: 0xa98e4b, location: 0.83540)]),
        .init(name: "Crimson Moon", angle: 64.0, stops: [.init(rgb: 0x950909, location: 0.16170), .init(rgb: 0x000000, location: 0.72000)]),
        .init(name: "Midnight Blurple", angle: 48.0, stops: [.init(rgb: 0x5348ca, location: 0.11210), .init(rgb: 0x140730, location: 0.61920)]),
        .init(name: "Mars", angle: 170.0, stops: [.init(rgb: 0x895240, location: 0.14610), .init(rgb: 0x8f4343, location: 0.74620)]),
        .init(name: "Dusk", angle: 180.0, stops: [.init(rgb: 0x665069, location: 0.12840), .init(rgb: 0x91a3d1, location: 0.85990)]),
        .init(name: "Under the Sea", angle: 179.0, stops: [.init(rgb: 0x647962, location: 0.01910), .init(rgb: 0x588575, location: 0.48990), .init(rgb: 0x6a8482, location: 0.96350)]),
        .init(name: "Retro Storm", angle: 148.0, stops: [.init(rgb: 0x3a7ca1, location: 0.05640), .init(rgb: 0x58579a, location: 0.26380), .init(rgb: 0x58579a, location: 0.49920), .init(rgb: 0x3a7ca1, location: 0.73120)]),
        .init(name: "Neon Nights", angle: 180.0, stops: [.init(rgb: 0x01a89e, location: 0.00000), .init(rgb: 0x7d60ba, location: 0.50000), .init(rgb: 0xb43898, location: 1.00000)]),
        .init(name: "Strawberry Lemonade", angle: 161.0, stops: [.init(rgb: 0xaf1a6c, location: 0.18790), .init(rgb: 0xc26b20, location: 0.49760), .init(rgb: 0xe7a525, location: 0.80720)]),
        .init(name: "Aurora", angle: 239.0, stops: [.init(rgb: 0x062053, location: 0.10390), .init(rgb: 0x191fbb, location: 0.26870), .init(rgb: 0x13929a, location: 0.48310), .init(rgb: 0x218573, location: 0.64980), .init(rgb: 0x051a81, location: 0.92500)]),
        .init(name: "Sepia", angle: 69.0, stops: [.init(rgb: 0x857664, location: 0.14140), .init(rgb: 0x5b4421, location: 0.60350)]),
        .init(name: "Blurple Twilight", angle: 47.0, stops: [.init(rgb: 0x2c3fe7, location: 0.11180), .init(rgb: 0x261d83, location: 0.64540)]),
        .init(name: "Memory Lane", angle: 180.0, stops: [.init(rgb: 0x7289da, location: 0.04000), .init(rgb: 0x4e5d94, location: 0.96000)]),
        .init(name: "Hexagon", angle: 135.0, stops: [.init(rgb: 0x4645ff, location: 0.00000), .init(rgb: 0xaf01f3, location: 0.33330), .init(rgb: 0xff6698, location: 0.66670), .init(rgb: 0xf89a03, location: 1.00000)]),
    ]
}
