import SwiftUI

@main
struct HompCordApp: App {
    @StateObject private var store = HompStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                Group {
                    if store.mode == .signedOut {
                        EntryView()
                    } else {
                        MainShellView()
                    }
                }
                .environmentObject(store)
                .environment(\.hompPalette, store.palette)
                .preferredColorScheme(.dark)
                .tint(store.palette.accent)

                if store.appLockEnabled && store.isAppLocked {
                    AppLockView()
                        .environmentObject(store)
                        .environment(\.hompPalette, store.palette)
                        .transition(.opacity)
                        .zIndex(100)
                }
            }
            .fullScreenCover(isPresented: $store.showLoginSheet) {
                LoginWebViewSheet { token in
                    store.completeWebLogin(token: token)
                }
                .environment(\.hompPalette, store.palette)
            }
            .sheet(item: $store.activeProfileRequest) { req in
                UserProfileSheet(userId: req.userId, guildId: req.guildId)
                    .environmentObject(store)
                    .environment(\.hompPalette, store.palette)
            }
            .sheet(isPresented: Binding(
                get: { store.activeEmbedURL != nil },
                set: { if !$0 { store.activeEmbedURL = nil } }
            )) {
                if let url = store.activeEmbedURL {
                    EmbedPlayerSheet(url: url)
                        .environment(\.hompPalette, store.palette)
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { store.activeImageURL != nil },
                set: { if !$0 { store.activeImageURL = nil } }
            )) {
                if let url = store.activeImageURL {
                    ImageViewerSheet(url: url)
                }
            }
            .alert("Помилка", isPresented: Binding(
                get: { store.toastError != nil },
                set: { if !$0 { store.toastError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.toastError ?? "")
            }
            .alert("HompCord", isPresented: Binding(
                get: { store.toastInfo != nil },
                set: { if !$0 { store.toastInfo = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.toastInfo ?? "")
            }
            .onChange(of: scenePhase) { phase in
                if phase == .background { store.stopBroadcast() }
                if phase == .background && store.appLockEnabled {
                    store.isAppLocked = true
                }
            }
        }
    }
}
