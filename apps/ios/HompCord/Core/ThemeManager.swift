import SwiftUI

extension Color {
    // A non-zero high byte distinguishes opaque black from an unset color in egui.
    var packedRGB: UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return 0 }
        func byte(_ value: CGFloat) -> UInt32 { UInt32(min(255, max(0, (value * 255).rounded()))) }
        return 0xff000000 | (byte(r) << 16) | (byte(g) << 8) | byte(b)
    }

    init(hexRGB: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hexRGB >> 16) & 0xFF) / 255.0,
            green: Double((hexRGB >> 8) & 0xFF) / 255.0,
            blue: Double(hexRGB & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    init?(rgbaBytes: [Int]) {
        guard rgbaBytes.count == 4 else { return nil }
        self.init(
            .sRGB,
            red: Double(max(0, min(255, rgbaBytes[0]))) / 255.0,
            green: Double(max(0, min(255, rgbaBytes[1]))) / 255.0,
            blue: Double(max(0, min(255, rgbaBytes[2]))) / 255.0,
            opacity: Double(max(0, min(255, rgbaBytes[3]))) / 255.0
        )
    }
}

/// Active theme palette mapped from base ("dark", "ash", "onyx") plus any
/// BetterDiscord / Vencord CSS translation returned by `homp_plugins::theme`.
struct HompPalette: Equatable {
    var base: String = "dark"
    var bgPrimary: Color
    var bgSecondary: Color
    var bgSecondaryAlt: Color
    var bgTertiary: Color
    var bgFloating: Color
    var bgCard: Color
    var inputBg: Color
    var textNormal: Color
    var textMuted: Color
    var headerPrimary: Color
    var textLink: Color
    var accent: Color
    var danger: Color
    var wallpaperURL: URL?

    static func basePalette(_ name: String) -> HompPalette {
        switch name.lowercased() {
        case "onyx":
            return HompPalette(
                base: "onyx",
                bgPrimary: Color(hexRGB: 0x000000),
                bgSecondary: Color(hexRGB: 0x000000),
                bgSecondaryAlt: Color(hexRGB: 0x050507),
                bgTertiary: Color(hexRGB: 0x000000),
                bgFloating: Color(hexRGB: 0x16161B),
                bgCard: Color(hexRGB: 0x121217),
                inputBg: Color(hexRGB: 0x101013),
                textNormal: Color(hexRGB: 0xF2F3F5),
                textMuted: Color(hexRGB: 0x8E929B),
                headerPrimary: .white,
                textLink: Color(hexRGB: 0x4EA1FF),
                accent: Color(hexRGB: 0x5865F2),
                danger: Color(hexRGB: 0xDA373C),
                wallpaperURL: nil
            )
        case "ash":
            return HompPalette(
                base: "ash",
                bgPrimary: Color(hexRGB: 0x323339),
                bgSecondary: Color(hexRGB: 0x2C2D32),
                bgSecondaryAlt: Color(hexRGB: 0x232428),
                bgTertiary: Color(hexRGB: 0x1E1F22),
                bgFloating: Color(hexRGB: 0x1F2024),
                bgCard: Color(hexRGB: 0x2C2D32),
                inputBg: Color(hexRGB: 0x393A41),
                textNormal: Color(hexRGB: 0xDBDEE1),
                textMuted: Color(hexRGB: 0xABACB2),
                headerPrimary: Color(hexRGB: 0xF2F3F5),
                textLink: Color(hexRGB: 0x00A8FC),
                accent: Color(hexRGB: 0x5865F2),
                danger: Color(hexRGB: 0xDA373C),
                wallpaperURL: nil
            )
        default: // "dark"
            return HompPalette(
                base: "dark",
                bgPrimary: Color(hexRGB: 0x1A1A1E),
                bgSecondary: Color(hexRGB: 0x121214),
                bgSecondaryAlt: Color(hexRGB: 0x121214),
                bgTertiary: Color(hexRGB: 0x121214),
                bgFloating: Color(hexRGB: 0x242429),
                bgCard: Color(hexRGB: 0x202024),
                inputBg: Color(hexRGB: 0x222327),
                textNormal: Color(hexRGB: 0xEFEFF1),
                textMuted: Color(hexRGB: 0x96979E),
                headerPrimary: .white,
                textLink: Color(hexRGB: 0x3BA5E8),
                accent: Color(hexRGB: 0x5865F2),
                danger: Color(hexRGB: 0xED4245),
                wallpaperURL: nil
            )
        }
    }

    static func applying(_ result: ThemeTranslationResult) -> HompPalette {
        var p = basePalette(result.config.base)
        func pick(_ key: String, fallback: Color) -> Color {
            guard let bytes = result.palette[key], let color = Color(rgbaBytes: bytes) else {
                return fallback
            }
            return color
        }
        p.bgPrimary = pick("bg_primary", fallback: p.bgPrimary)
        p.bgSecondary = pick("bg_secondary", fallback: p.bgSecondary)
        p.bgSecondaryAlt = pick("bg_secondary_alt", fallback: p.bgSecondaryAlt)
        p.bgTertiary = pick("bg_tertiary", fallback: p.bgTertiary)
        p.bgFloating = pick("bg_floating", fallback: p.bgFloating)
        p.bgCard = pick("bg_card", fallback: p.bgCard)
        p.inputBg = pick("input_bg", fallback: p.inputBg)
        p.textNormal = pick("text_normal", fallback: p.textNormal)
        p.textMuted = pick("text_muted", fallback: p.textMuted)
        p.headerPrimary = pick("header_primary", fallback: p.headerPrimary)
        p.textLink = pick("text_link", fallback: p.textLink)
        p.accent = pick("accent", fallback: p.accent)
        p.danger = pick("danger", fallback: p.danger)
        if let wp = result.wallpaper, let url = URL(string: wp), url.scheme == "https" {
            p.wallpaperURL = url
        }
        return p
    }
}

private struct HompPaletteKey: EnvironmentKey {
    static let defaultValue = HompPalette.basePalette("dark")
}

extension EnvironmentValues {
    var hompPalette: HompPalette {
        get { self[HompPaletteKey.self] }
        set { self[HompPaletteKey.self] = newValue }
    }
}

func statusColor(_ status: String) -> Color {
    switch status {
    case "online": return Color(hexRGB: 0x23A55A)
    case "idle": return Color(hexRGB: 0xF0B232)
    case "dnd": return Color(hexRGB: 0xF23F43)
    default: return Color(hexRGB: 0x80848E)
    }
}
