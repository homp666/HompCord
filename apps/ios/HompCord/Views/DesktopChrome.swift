import SwiftUI

// Resolve the PNG explicitly because the binary shares its basename.
extension Image {
    static let hompMark: Image = {
        guard let path = Bundle.main.path(forResource: "hompcord", ofType: "png"),
              let image = UIImage(contentsOfFile: path) else {
            return Image(systemName: "bubble.left.and.bubble.right.fill")
        }
        return Image(uiImage: image)
    }()
}


/// Same Lucide code points as apps/hompcord/src/style.rs.
struct DesktopIcon: View {
    let glyph: String
    let label: String
    init(_ glyph: String, _ label: String) {
        self.glyph = glyph
        self.label = label
    }
    var body: some View {
        Text(glyph).font(.custom("lucide", fixedSize: 20))
            .frame(width: 44, height: 44).contentShape(Rectangle())
            .accessibilityLabel(label)
    }
}

struct DesktopHeader: View {
    let title: String
    let glyph: String
    @Environment(\.hompPalette) private var palette
    var body: some View {
        HStack(spacing: 0) {
            DesktopIcon(glyph, title).foregroundStyle(palette.textMuted).accessibilityHidden(true)
            Text(title).font(.headline).foregroundStyle(palette.headerPrimary)
            Spacer()
        }.padding(.leading, 4).frame(height: 52).background(palette.bgSecondary)
            .overlay(alignment: .bottom) { Divider() }
    }
}

struct DesktopSearch: View {
    @Binding var query: String
    let prompt: String
    @Environment(\.hompPalette) private var palette
    var body: some View {
        HStack(spacing: 0) {
            DesktopIcon("\u{E721}", prompt).accessibilityHidden(true)
            TextField(prompt, text: $query).autocorrectionDisabled().foregroundStyle(palette.textNormal)
            if !query.isEmpty {
                Button { query = "" } label: { DesktopIcon("\u{F104D}", "Очистити") }
            }
        }
        .foregroundStyle(palette.textMuted)
        .background(palette.bgSecondary, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.textMuted.opacity(0.25)))
    }
}
