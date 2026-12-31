import SwiftUI

enum SettingsPage: String, Hashable {
    case plugins, studio, connection, about, account, privacy, chat, notifications
    case nitro, boosts, subscriptions, gifts, billing, shop, css

    var item: (String, String) {
        switch self {
        case .plugins: return ("Плагіни HompCord", "puzzlepiece.extension.fill")
        case .studio: return ("Оформлення", "paintpalette.fill")
        case .connection: return ("З’єднання з Discord", "antenna.radiowaves.left.and.right")
        case .about: return ("Про нас", "questionmark.circle.fill")
        case .account: return ("Акаунт", "person.fill")
        case .privacy: return ("Дані й конфіденційність", "shield.lefthalf.filled")
        case .chat: return ("Чат", "bubble.left.and.bubble.right.fill")
        case .notifications: return ("Сповіщення", "bell.fill")
        case .nitro: return ("Nitro", "bolt.circle.fill")
        case .boosts: return ("Прискорення сервера", "diamond.fill")
        case .subscriptions: return ("Передплати", "arrow.triangle.2.circlepath")
        case .gifts: return ("Перелік подарунків", "gift.fill")
        case .billing: return ("Виставлення рахунків", "creditcard.fill")
        case .shop: return ("Магазин", "bag.fill")
        case .css: return ("Теми й QuickCSS", "chevron.left.forwardslash.chevron.right")
        }
    }
}

struct SettingsView: View {
    @Binding var selectedTab: Int
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var query = ""
    @State private var page: SettingsPage?
    @State private var signedOutPrompt = false

    private let groups: [(String, [SettingsPage])] = [
        ("HOMPCORD", [.plugins, .studio, .connection, .about]),
        ("ОСНОВНІ", [.account, .privacy, .chat, .notifications]),
        ("ВИСТАВЛЕННЯ РАХУНКУ", [.nitro, .boosts, .subscriptions, .gifts, .billing, .shop]),
        ("НАЛАШТУВАННЯ ЗАСТОСУНКУ", [.css])
    ]

    init(selectedTab: Binding<Int>) {
        _selectedTab = selectedTab
        #if targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--demo") {
            _page = State(initialValue: [SettingsPage.studio, .nitro, .connection].first { args.contains("--" + $0.rawValue) })
        }
        #endif
    }

    var body: some View {
        GeometryReader { bounds in
            let wide = bounds.size.width >= 720
            HStack(spacing: 0) {
                if wide || page == nil {
                    sidebar
                        .frame(width: wide ? 268 : nil)
                        .background(palette.bgSecondary)
                }
                if wide || page != nil {
                    let showing = page ?? .account
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            if !wide {
                                Button { page = nil } label: { DesktopIcon("\u{E72B}", "Назад") }
                                    .accessibilityIdentifier("preferences.back")
                            }
                            Text(showing.item.0).font(.headline).padding(.leading, wide ? 16 : 0)
                            Spacer()
                        }
                        .frame(height: 52).foregroundStyle(palette.headerPrimary)
                        .overlay(alignment: .bottom) { Divider() }
                        destination(showing).id(showing)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .background(palette.bgPrimary)
                }
            }.frame(width: bounds.size.width, height: bounds.size.height)
        }
        .background(palette.bgSecondary.ignoresSafeArea())
    }

    @ViewBuilder private func destination(_ target: SettingsPage) -> some View {
        switch target {
        case .studio: ThemeStudio(embedded: true)
        case .connection: ConnectionPanel()
        case .nitro: NitroPage()
        case .subscriptions, .gifts, .boosts, .billing, .shop:
            CommercePanel(page: target)
        default: SettingsDetail(page: target)
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    if let id = store.currentUser?.id {
                        store.activeProfileRequest = .init(userId: id, guildId: nil)
                    }
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(user: store.currentUser, size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(store.currentUser?.displayName ?? "HompCord").font(.headline)
                            Text(store.mode == .demo ? "Демо · Переглянути профіль" : "Переглянути профіль")
                                .font(.caption).foregroundStyle(palette.textMuted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }.padding(10).background(palette.bgCard, in: RoundedRectangle(cornerRadius: 10))
                }
                DesktopSearch(query: $query, prompt: "Пошук").accessibilityIdentifier("preferences.search")
                ForEach(groups.indices, id: \.self) { i in
                    let visible = groups[i].1.filter(matches)
                    if !visible.isEmpty {
                        if i != 0 { Divider().padding(.vertical, 4) }
                        Text(groups[i].0).font(.system(size: 11, weight: .bold))
                            .foregroundStyle(i == 0 ? Color(hexRGB: 0xff5939) : palette.textMuted)
                            .padding(.horizontal, 10).padding(.top, 6)
                        VStack(spacing: 1) {
                            ForEach(visible, id: \.self) { item in row(item) }
                        }
                    }
                }
                if query.isEmpty {
                    Divider()
                    Button { signedOutPrompt = true } label: {
                        Label(store.mode == .demo ? "Вийти з демо" : "Вийти", systemImage: "rectangle.portrait.and.arrow.right")
                            .frame(minHeight: 44).padding(.horizontal, 12).foregroundStyle(palette.danger)
                    }
                } else if !groups.contains(where: { $0.1.contains(where: matches) }) {
                    Text("Нічого не знайдено").foregroundStyle(palette.textMuted).padding()
                }
            }.padding(14)
        }
        .foregroundStyle(palette.textNormal).buttonStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("Вийти з HompCord?", isPresented: $signedOutPrompt, titleVisibility: .visible) {
            Button("Вийти", role: .destructive) { Task { await store.signOut() } }
            Button("Скасувати", role: .cancel) {}
        }
    }

    private func matches(_ item: SettingsPage) -> Bool {
        let keywords = item.item.0 + " " + item.rawValue + (item == .studio ? " Theme Studio" : "")
        return query.isEmpty || keywords.localizedCaseInsensitiveContains(query)
    }

    private func row(_ item: SettingsPage) -> some View {
        let selected = page == item
        return Button {
            if item == .plugins { selectedTab = 2 } else { page = item }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.item.1).frame(width: 24)
                Text(item.item.0).font(.system(size: 16, weight: selected ? .semibold : .regular))
                Spacer(minLength: 0)
                if item == .nitro {
                    Text("NITRO").italic().font(.system(size: 11, weight: .black)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(LinearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: Capsule())
                }
            }.padding(.horizontal, 10).frame(minHeight: 44)
            .background(selected ? palette.accent.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(alignment: .leading) { if selected { Capsule().fill(palette.accent).frame(width: 3, height: 19) } }
            .contentShape(Rectangle())
        }.accessibilityIdentifier("preferences." + item.rawValue)
    }
}
