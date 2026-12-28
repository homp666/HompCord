import SwiftUI

struct MainShellView: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            ChannelsHomeView()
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

            SettingsView()
                .tabItem {
                    Label("Налаштування", systemImage: "gearshape.fill")
                }
                .tag(3)
        }
        .tint(palette.accent)
        .toolbarBackground(palette.bgSecondaryAlt, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }
}
