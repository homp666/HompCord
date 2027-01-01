import SwiftUI

struct MainShellView: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @AppStorage("studio.active") private var studio = Data()
    @State private var selectedTab = 0

    init() {
        #if targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--demo") {
            if args.contains("--friends") { _selectedTab = State(initialValue: 1) }
            if args.contains("--plugins") { _selectedTab = State(initialValue: 2) }
            if ["--studio", "--settings", "--nitro", "--connection"].contains(where: { args.contains($0) }) { _selectedTab = State(initialValue: 3) }
        }
        #endif
    }

    private var colors: HompPalette {
        guard let theme = try? JSONDecoder().decode(GradientPreset.self, from: studio) else { return palette }
        var result = palette
        func surface(_ base: Double, _ tint: Double) -> Color {
            func component(_ shift: Int) -> Double {
                let value = Double((theme.start >> shift) & 255)
                return (base + tint * theme.intensity * value) / 255
            }
            return Color(red: component(16), green: component(8), blue: component(0))
        }
        result.accent = Color(hexRGB: theme.start)
        result.bgPrimary = surface(18, 0.13)
        result.bgSecondary = surface(11, 0.10)
        result.bgSecondaryAlt = result.bgSecondary
        result.bgTertiary = surface(9, 0.09)
        result.bgCard = surface(23, 0.14)
        result.inputBg = surface(26, 0.15)
        return result
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            ChannelsHomeView(selectedTab: $selectedTab)
                .tabItem {
                    Label("Чати", systemImage: "bubble.left.and.bubble.right.fill")
                }
                .tag(0)

            FriendsView()
                .tabItem {
                    Label("Друзі", systemImage: "person.2.fill")
                }
                .tag(1)

            PluginsView()
                .tabItem {
                    Label("Плагіни", systemImage: "puzzlepiece.extension.fill")
                }
                .tag(2)

            SettingsView(selectedTab: $selectedTab)
                .tabItem {
                    Label("Налаштування", systemImage: "gearshape.fill")
                }
                .tag(3)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            CallBar()
            if store.mode == .live && (store.connection != .connected || !store.receivedReady) {
                HStack(spacing: 10) {
                    if store.connection == .connecting || store.connection == .connected {
                        ProgressView().controlSize(.small)
                    }
                    Text(store.connectionLabel)
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }.padding(12).background(colors.bgFloating)
            }
        }
        .environment(\.hompPalette, colors)
        .tint(palette.accent)
        .toolbarBackground(palette.bgSecondaryAlt, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }
}
