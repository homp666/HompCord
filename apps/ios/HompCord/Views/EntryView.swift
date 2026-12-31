import SwiftUI

struct EntryView: View {
    @EnvironmentObject private var store: HompStore
    @State private var web = false
    @State private var confirmNative = false

    var body: some View {
        Group {
            if web {
                DiscordWebView { web = false }
            } else {
                RustSurface(snapshot: MobileSnapshot()) { action in
                    switch action {
                    case "demo": store.startDemo()
                    case "web": web = true
                    case "login": confirmNative = true
                    default: break
                    }
                }
            }
        }
        .background(Color(hexRGB: 0x121214).ignoresSafeArea())
        .alert("Вхід у сторонній клієнт", isPresented: $confirmNative) {
            Button("Продовжити") { store.showLoginSheet = true }
            Button("Вебрежим Discord") { web = true }
            Button("Скасувати", role: .cancel) {}
        } message: {
            Text("HompCord використовує сеанс Discord для роботи чатів і плагінів. Discord може обмежити акаунт. У вебрежимі відкривається сайт discord.com без плагінів HompCord.")
        }
        #if targetEnvironment(simulator)
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("--discord-web") { web = true }
        }
        #endif
    }
}
