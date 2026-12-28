import SwiftUI

extension Color {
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
                bgPrimary: Color(hexRGB: 0x070709),
                bgSecondary: Color(hexRGB: 0x0E0E11),
                bgSecondaryAlt: Color(hexRGB: 0x050507),
                bgTertiary: Color(hexRGB: 0x000000),
                bgFloating: Color(hexRGB: 0x16161B),
                bgCard: Color(hexRGB: 0x121217),
                inputBg: Color(hexRGB: 0x19191F),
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
                bgPrimary: Color(hexRGB: 0x313338),
                bgSecondary: Color(hexRGB: 0x2B2D31),
                bgSecondaryAlt: Color(hexRGB: 0x232428),
                bgTertiary: Color(hexRGB: 0x1E1F22),
                bgFloating: Color(hexRGB: 0x1F2024),
                bgCard: Color(hexRGB: 0x2B2D31),
                inputBg: Color(hexRGB: 0x383A40),
                textNormal: Color(hexRGB: 0xDBDEE1),
                textMuted: Color(hexRGB: 0x949BA4),
                headerPrimary: Color(hexRGB: 0xF2F3F5),
                textLink: Color(hexRGB: 0x00A8FC),
                accent: Color(hexRGB: 0x5865F2),
                danger: Color(hexRGB: 0xDA373C),
                wallpaperURL: nil
            )
        default: // "dark"
            return HompPalette(
                base: "dark",
                bgPrimary: Color(hexRGB: 0x1A1B1E),
                bgSecondary: Color(hexRGB: 0x141518),
                bgSecondaryAlt: Color(hexRGB: 0x101114),
                bgTertiary: Color(hexRGB: 0x0B0C0F),
                bgFloating: Color(hexRGB: 0x222429),
                bgCard: Color(hexRGB: 0x202227),
                inputBg: Color(hexRGB: 0x26282E),
                textNormal: Color(hexRGB: 0xECEDEF),
                textMuted: Color(hexRGB: 0x9297A1),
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
