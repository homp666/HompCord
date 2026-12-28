import SwiftUI

enum MarkdownRenderer {
    /// Renders Discord inline markdown (`**bold**`, `*italic*`, `` `code` ``,
    /// `~~strike~~`, links, `<@id>` mentions, and `||spoilers||`) into AttributedString.
    static func render(_ raw: String, palette: HompPalette, revealSpoilers: Bool, userNames: [String: String]) -> AttributedString {
        var processed = raw

        // Replace `<@id>` and `<@!id>` mentions with readable @Name
        if let regex = try? NSRegularExpression(pattern: "<@!?(\\d+)>") {
            let ns = processed as NSString
            let matches = regex.matches(in: processed, range: NSRange(location: 0, length: ns.length)).reversed()
            for m in matches {
                let id = ns.substring(with: m.range(at: 1))
                let label = userNames[id].map { "@\($0)" } ?? "@user"
                processed = (processed as NSString).replacingCharacters(in: m.range, with: "**\(label)**")
            }
        }

        // Mask or reveal ||spoilers||
        if let spoilerRegex = try? NSRegularExpression(pattern: "\\|\\|(.+?)\\|\\|", options: [.dotMatchesLineSeparators]) {
            let ns = processed as NSString
            let matches = spoilerRegex.matches(in: processed, range: NSRange(location: 0, length: ns.length)).reversed()
            for m in matches {
                let inner = ns.substring(with: m.range(at: 1))
                let replacement = revealSpoilers ? inner : String(repeating: "█", count: min(max(inner.count, 4), 16))
                processed = (processed as NSString).replacingCharacters(in: m.range, with: replacement)
            }
        }

        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        if var attr = try? AttributedString(markdown: processed, options: options) {
            for run in attr.runs {
                if run.link != nil {
                    attr[run.range].foregroundColor = palette.textLink
                } else if run.inlinePresentationIntent?.contains(.code) == true {
                    attr[run.range].backgroundColor = palette.inputBg
                    attr[run.range].font = .system(.callout, design: .monospaced)
                }
            }
            return attr
        }
        return AttributedString(processed)
    }

    static func containsSpoiler(_ text: String) -> Bool {
        text.contains("||")
    }

    static func formatTimestamp(_ iso: String) -> String {
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        guard let date = f1.date(from: iso) ?? f2.date(from: iso) else {
            return ""
        }
        let cal = Calendar.current
        let tf = DateFormatter()
        if cal.isDateInToday(date) {
            tf.dateFormat = "HH:mm"
            return tf.string(from: date)
        } else if cal.isDateInYesterday(date) {
            tf.dateFormat = "HH:mm"
            return "вчора \(tf.string(from: date))"
        } else {
            tf.dateFormat = "dd.MM HH:mm"
            return tf.string(from: date)
        }
    }
}
