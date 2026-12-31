import SwiftUI

private struct NitroCatalog: Decodable {
    struct Plan: Decodable, Identifiable {
        let id, name: String
        let from, to: UInt32
        let checkout: URL
        let perks: [[String]]
    }
    let plans: [Plan]
    let hero: [DesktopGradient.Stop]
    let gift: URL

    static let shared: NitroCatalog? = {
        guard let source = hc_nitro_catalog() else { return nil }
        return try? JSONDecoder().decode(Self.self, from: Data(String(cString: source).utf8))
    }()
}

extension DiscordUser {
    var nitroName: String? {
        switch premiumType {
        case 1: return "Nitro Classic"
        case 2: return "Nitro"
        case 3: return "Nitro Basic"
        default: return nil
        }
    }
}

struct NitroPage: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var prices: [String:String] = [:]
    @State private var checkout: URL?
    @Environment(\.openURL) private var openURL
    private var live: Bool { store.mode == .live && store.receivedReady && store.connection == .connected }

    var body: some View {
        ScrollView {
            if let catalog = NitroCatalog.shared {
                VStack(spacing: 16) {
                    hero(catalog)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16, alignment: .top)], spacing: 16) {
                        ForEach(catalog.plans) { plan in planCard(plan) }
                    }
                    Link("Порівняти всі переваги на discord.com ↗", destination: URL(string: "https://discord.com/nitro")!)
                        .font(.subheadline.bold()).foregroundStyle(palette.textLink).padding(.bottom)
                }.frame(maxWidth: 696).padding(14).frame(maxWidth: .infinity)
            } else {
                Link("Nitro на discord.com", destination: URL(string: "https://discord.com/nitro")!).padding()
            }
        }
        .background(palette.bgPrimary)
        .task(id: live) {
            guard live else { prices = [:]; return }
            for (id, page) in [("basic", HompCoreBridge.AccountPage.basic), ("nitro", HompCoreBridge.AccountPage.nitro)] {
                let response = try? await HompCoreBridge.shared.summary(page)
                guard !Task.isCancelled else { return }
                prices[id] = response?.monthly
            }
        }
        .alert("Перейти на discord.com?", isPresented: Binding(get: { checkout != nil }, set: { if !$0 { checkout = nil } }), presenting: checkout) { target in
            Button("Відкрити Discord") { openURL(target) }
            Button("Скасувати", role: .cancel) {}
        } message: { _ in
            Text("Ціну, умови й оплату підтверджуєш у Discord. HompCord не приймає платіжні дані.")
        }
    }

    private func hero(_ catalog: NitroCatalog) -> some View {
        let colors = Gradient(stops: catalog.hero.map { Gradient.Stop(color: Color(hexRGB: $0.rgb), location: CGFloat($0.location / 1.2301)) })
        return VStack(spacing: 14) {
            Image(systemName: "bolt.circle.fill").font(.system(size: 32, weight: .black))
            Text(store.currentUser?.nitroName.map { "ТВОЯ ПЕРЕДПЛАТА\n" + $0.uppercased() } ?? "ВІДКРИЙТЕ ДЛЯ СЕБЕ СВІТ ПЕРЕВАГ NITRO")
                .font(.system(size: 23, weight: .black, design: .rounded))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 9)
            Text(store.mode == .demo ? "Демо · актуальні ціни доступні у Discord" : "Ціну та умови підтверджує Discord")
                .font(.subheadline).multilineTextAlignment(.center)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { heroActions(catalog) }.fixedSize()
                VStack(spacing: 8) { heroActions(catalog) }
            }
        }
        .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(gradient: colors, startPoint: UnitPoint(x: 0.67, y: -0.18), endPoint: UnitPoint(x: 0.28, y: 1.08))
                .overlay {
                    GeometryReader { g in
                        ForEach(0..<6, id: \.self) { i in
                            let x: [CGFloat] = [0.09,0.18,0.048,0.88,0.948,0.81]
                            let y: [CGFloat] = [0.19,0.08,0.41,0.16,0.51,0.07]
                            Image(systemName: "sparkle").font(.system(size: i % 2 == 0 ? 17 : 10))
                                .foregroundStyle(.white).position(x: g.size.width*x[i], y: g.size.height*y[i])
                        }
                    }
                }.accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func heroActions(_ catalog: NitroCatalog) -> some View {
        if let full = catalog.plans.first(where: { $0.id == "nitro" }) {
            Button {
                checkout = store.currentUser?.nitroName == nil ? full.checkout : URL(string: "https://discord.com/settings/subscriptions")
            } label: {
                Label(store.currentUser?.nitroName == nil ? "Підписатися" : "Керувати", systemImage: "bolt.fill")
                    .font(.subheadline.bold()).padding(.horizontal, 12).frame(minHeight: 44)
                    .foregroundStyle(Color(hexRGB: 0x4651ce)).background(.white, in: RoundedRectangle(cornerRadius: 9))
            }.accessibilityIdentifier("nitro.subscribe")
        }
        Button { checkout = catalog.gift } label: {
            Label("Подарувати Nitro", systemImage: "gift.fill")
                .font(.subheadline.bold()).padding(.horizontal, 12).frame(minHeight: 44)
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white))
        }.accessibilityIdentifier("nitro.gift")
    }

    private func planCard(_ plan: NitroCatalog.Plan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("NITRO").font(.system(size: 32, weight: .black, design: .rounded)).italic()
                    if plan.id == "basic" {
                        Text("BASIC").font(.system(size: 15, weight: .heavy, design: .rounded)).italic()
                    }
                    if let price = prices[plan.id] {
                        Text("\(price) / міс.").font(.subheadline.bold()).padding(.top, 6)
                    }
                }
                Spacer()
                Image(systemName: plan.id == "basic" ? "paperplane.circle.fill" : "bolt.circle.fill")
                    .font(.system(size: 63, weight: .bold)).symbolRenderingMode(.hierarchical)
                    .rotationEffect(.degrees(10)).accessibilityHidden(true)
            }
            ForEach(plan.perks.indices, id: \.self) { i in
                let perk = plan.perks[i]
                let feature = self.feature(perk.first ?? "", perk.last ?? "")
                HStack(spacing: 10) {
                    Image(systemName: feature.0).frame(width: 22)
                    Text(feature.1).font(.subheadline.weight(.medium))
                }
            }
            Button { checkout = plan.checkout } label: {
                Text(prices[plan.id] == nil ? "Ціна й умови на Discord ↗" : "Підписатися на " + plan.name)
                    .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white.opacity(0.16), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.65)))
            }.accessibilityIdentifier("nitro.plan." + plan.id)
        }.foregroundStyle(.white).padding(18)
        .background(LinearGradient(colors: [Color(hexRGB: plan.from), Color(hexRGB: plan.to)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func feature(_ id: String, _ label: String) -> (String,String) {
        switch id {
        case "upload": return ("arrow.up.to.line", "Файли до " + (label.components(separatedBy: " ").first ?? ""))
        case "emoji": return ("face.smiling", "Власні емодзі всюди")
        case "super-reaction": return ("sparkles", "Необмежені суперреакції")
        case "nitro": return ("bolt.circle", "Значок у профілі")
        case "screen": return ("video", "HD-трансляції в Discord")
        case "boost": return ("diamond", "2 прискорення сервера")
        case "profile": return ("person.crop.circle", "Власне оформлення профілю")
        default: return ("checkmark",label)
        }
    }
}
