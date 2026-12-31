import SwiftUI

struct CommercePanel: View {
    let page: SettingsPage
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var response: CommerceSummary?
    @State private var failed = false
    @State private var search = ""
    @State private var retry = 0

    private var source: HompCoreBridge.AccountPage? {
        switch page {
        case .subscriptions: return .subscriptions
        case .boosts: return .boosts
        case .gifts: return .gifts
        case .shop: return .shop
        default: return nil
        }
    }

    private var discord: (String, String) {
        switch page {
        case .shop: return ("Усі товари", "shop")
        case .subscriptions: return ("Керувати передплатами", "settings/subscriptions")
        case .boosts: return ("Керувати прискореннями", "settings/premium-guild-subscription")
        case .gifts: return ("Відкрити подарунки", "settings/gift-inventory")
        default: return ("Платежі та квитанції", "settings/billing")
        }
    }

    private var live: Bool { store.mode == .live && store.connection == .connected && store.receivedReady }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: page.item.1).font(.largeTitle)
                    VStack(alignment: .leading) {
                        Text(page.item.0).font(.title3.bold())
                        Text(store.mode == .demo ? "Деморежим" : store.currentUser?.displayName ?? "Discord").font(.subheadline)
                    }
                    Spacer()
                }.padding(20).foregroundStyle(.white)
                    .background(LinearGradient(colors: [Color(hexRGB: 0x4851cf), Color(hexRGB: 0x9747c5)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 14))
                if page == .billing {
                    Text("Способи оплати й історія платежів відкриваються у Discord. HompCord не зберігає дані картки.")
                } else if store.mode == .demo {
                    Text("Увійди в HompCord, щоб побачити дані свого акаунта. Посилання відкривають справжній сайт Discord.")
                } else if !live {
                    Text(store.connectionLabel)
                } else if failed {
                    Text("Discord не повернув дані цього розділу.")
                    Button("Спробувати знову") { retry += 1 }.buttonStyle(.bordered)
                } else if let response {
                    details(response)
                } else {
                    ProgressView("Завантаження…")
                }
                Link(destination: URL(string: "https://discord.com/" + discord.1)!) {
                    Label(discord.0 + " · discord.com", systemImage: "arrow.up.right.square")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(palette.textLink).background(palette.bgCard, in: RoundedRectangle(cornerRadius: 10))
                }
                if page == .gifts {
                    Link("Подарувати Nitro ↗", destination: URL(string: "https://discord.com/store")!)
                }
                if page == .boosts {
                    ForEach(store.guilds) { guild in
                        HStack {
                            Text(guild.name).fontWeight(.semibold)
                            Spacer()
                            if let level = guild.boostLevel { Text("Рівень \(level)").font(.caption) }
                            if let count = guild.boosts { Label(String(count), systemImage: "diamond.fill").font(.caption) }
                        }.padding().background(palette.bgCard, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }.frame(maxWidth: 696).padding(16).frame(maxWidth: .infinity)
        }
        .foregroundStyle(palette.textNormal)
        .task(id: "\(live)-\(retry)") {
            response = nil
            failed = false
            guard live, let source else { return }
            let value = try? await HompCoreBridge.shared.summary(source)
            guard !Task.isCancelled else { return }
            response = value
            failed = value == nil
        }
    }

    @ViewBuilder private func details(_ result: CommerceSummary) -> some View {
        if let plans = result.plans {
            if plans.isEmpty { Text("Discord не повернув передплат Nitro.") }
            ForEach(plans.indices, id: \.self) { i in
                let plan = plans[i]
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nitro · " + plan.label).font(.headline)
                    if let end = plan.end {
                        Text("Кінець періоду · " + String(end.prefix(10))).font(.subheadline)
                    }
                }
            }
        }
        if let count = result.count {
            LabeledContent(page == .gifts ? "Подарунки" : "Усього прискорень", value: String(count))
        }
        if let used = result.used { LabeledContent("Використано", value: String(used)) }
        if let products = result.products {
            DesktopSearch(query: $search, prompt: "Пошук у магазині")
            let items = products.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
            if items.isEmpty { Text("Товарів не знайдено") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], spacing: 10) {
                ForEach(items) { item in
                    Link(destination: URL(string: "https://discord.com/shop#itemSkuId=" + item.id)!) {
                        VStack(spacing: 6) {
                            AsyncImage(url: item.picture) { image in
                                image.resizable().scaledToFit()
                            } placeholder: { Image(systemName: "bag").font(.largeTitle) }
                            .frame(height: 84)
                            Text(item.name).font(.subheadline.bold()).lineLimit(2)
                            if let price = item.regular { Text(price).font(.caption) }
                            if let nitro = item.nitro { Text("Nitro · " + nitro).font(.caption.bold()).foregroundStyle(palette.textLink) }
                        }.padding(10).frame(maxWidth: .infinity, minHeight: 170)
                        .background(palette.bgCard, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
        }
    }
}
