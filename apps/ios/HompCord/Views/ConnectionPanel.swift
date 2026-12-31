import SwiftUI

extension HompStore {
    var connectionLabel: String {
        if mode == .demo { return "Демо без підключення" }
        switch connection {
        case .offline: return "Поза мережею"
        case .connecting: return "Підключення до Discord…"
        case .connected: return receivedReady ? "Підключено до Discord" : "Синхронізація серверів…"
        case .disconnected: return "Зв’язок із Discord втрачено"
        }
    }
}

struct ConnectionPanel: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var result: String?
    @State private var testing = false

    private var live: Bool {
        store.mode == .live && store.connection == .connected && store.receivedReady
    }

    var body: some View {
        List {
            Section("Сеанс HompCord") {
                Label(store.connectionLabel, systemImage: live ? "checkmark.circle.fill" : "info.circle.fill")
                    .foregroundStyle(live ? Color.green : palette.textNormal)
                    .accessibilityIdentifier("connection.state")
                if store.mode == .demo {
                    Text("Це локальні приклади. Щоб побачити свої сервери, вийди з демо й вибери «Увійти в HompCord».").font(.subheadline)
                } else {
                    LabeledContent("Подія READY", value: store.receivedReady ? "Отримано" : "Очікуємо")
                    LabeledContent("Сервери", value: String(store.guilds.count))
                    LabeledContent("Приватні чати", value: String(store.privateChannels.count))
                }
            }.listRowBackground(palette.bgCard)
            Section("Доступність API") {
                Text("Запит до discord.com/api/v9/gateway перевіряє доступність служби без даних акаунта. Успішна відповідь не підтверджує вхід.").font(.subheadline)
                Button {
                    testing = true
                    Task { await checkService() }
                } label: {
                    HStack {
                        Text("Перевірити Discord")
                        if testing { ProgressView() }
                    }
                }.disabled(testing).accessibilityIdentifier("connection.check")
                if let result { Text(result).font(.subheadline).accessibilityIdentifier("connection.result") }
                Link("Стан служб Discord", destination: URL(string: "https://discordstatus.com/")!)
            }.listRowBackground(palette.bgCard)
        }.scrollContentBackground(.hidden).background(palette.bgPrimary)
    }

    private func checkService() async {
        defer { testing = false }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 15
        let client = URLSession(configuration: config)
        defer { client.invalidateAndCancel() }
        do {
            let (data, response) = try await client.data(from: URL(string: "https://discord.com/api/v9/gateway")!)
            let info = try JSONDecoder().decode([String:String].self, from: data)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.host == "discord.com", let address = info["url"], let url = URL(string: address),
                  url.scheme == "wss", url.host == "gateway.discord.gg" else { throw URLError(.badServerResponse) }
            result = "API доступний · gateway.discord.gg"
        } catch {
            result = "Не вдалося підтвердити відповідь Discord. Спробуй ще раз."
        }
    }
}
