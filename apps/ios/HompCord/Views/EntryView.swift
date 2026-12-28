import SwiftUI

struct EntryView: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [palette.bgTertiary, palette.bgPrimary, palette.bgSecondary],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [palette.accent, Color(hexRGB: 0x3BA5E8)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 96, height: 96)
                            .shadow(color: palette.accent.opacity(0.45), radius: 24, y: 12)
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    Text("HompCord")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.headerPrimary)

                    Text("Нативний SwiftUI-клієнт поверх\nспільного Rust-ядра · v0.7.0")
                        .font(.subheadline)
                        .foregroundStyle(palette.textMuted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Label("32 вбудовані плагіни HompPlugins та CSS-теми", systemImage: "puzzlepiece.extension.fill")
                    Label("Токен зберігається виключно в iOS Keychain", systemImage: "lock.shield.fill")
                    Label("Вхід через справжню discord.com у приватному WKWebView", systemImage: "safari.fill")
                }
                .font(.footnote)
                .foregroundStyle(palette.textNormal)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                VStack(spacing: 12) {
                    Button {
                        store.showLoginSheet = true
                    } label: {
                        HStack {
                            Image(systemName: "person.badge.key.fill")
                            Text("Увійти через Discord")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.white)
                    }

                    Button {
                        store.startDemo()
                    } label: {
                        HStack {
                            Image(systemName: "sparkles")
                            Text("Спробувати демо")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(palette.inputBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(palette.headerPrimary)
                    }
                }

                Text("HompCord не пов’язаний із Discord Inc. Використання стороннього клієнта може порушувати умови використання Discord. Нікому не передавайте токени, паролі чи коди 2FA.")
                    .font(.caption2)
                    .foregroundStyle(palette.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)

                Spacer()
            }
            .padding(24)
        }
    }
}
