import SwiftUI

struct ChannelsHomeView: View {
    @EnvironmentObject private var store: HompStore
    @State private var active: DiscordChannel?
    @State private var searching = false
    @AppStorage("studio.accent") private var accent = 0

    private var channels: [DiscordChannel] {
        guard let id = store.selectedGuildId else { return store.privateChannels }
        let guild = store.guilds.first { $0.id == id }
        return (guild?.channels ?? [])
            .filter { $0.isTextLike && !$0.isHiddenForEveryone(guildId: id) }
            .sorted { ($0.position ?? 0) < ($1.position ?? 0) }
    }

    private var snapshot: MobileSnapshot {
        MobileSnapshot(home: true, demo: store.mode == .demo,
                       connected: store.connection == .connected,
                       selected: store.selectedGuildId ?? "",
                       guilds: store.guilds.map { MobileRow(id: $0.id, title: $0.name) },
                       channels: channels.map { MobileRow(id: $0.id, title: ($0.isDM ? "" : "#  ") + $0.displayTitle) },
                       accent: UInt32(clamping: accent))
    }

    var body: some View {
        NavigationStack {
            RustSurface(snapshot: snapshot) { action in
                if action.hasPrefix("guild:") {
                    let id = String(action.dropFirst(6))
                    store.selectedGuildId = id.isEmpty ? nil : id
                } else if action.hasPrefix("channel:") {
                    open(String(action.dropFirst(8)))
                }
            }
            .navigationTitle("Чати")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button { searching = true } label: { Label("Пошук",systemImage:"magnifyingglass") }
            }
            .navigationDestination(isPresented: Binding(get: { active != nil }, set: { if !$0 { active = nil } })) {
                if let channel = active { ChatView(channel: channel) }
            }
            .sheet(isPresented: $searching) {
                SearchSheet(guildId: store.selectedGuildId,channelId: nil) { message in
                    searching = false
                    open(message.channelId)
                }
            }
        }
    }

    private func open(_ id: String) {
        guard var channel = channels.first(where: { $0.id == id }) else { return }
        channel.guildId = store.selectedGuildId
        active = channel
    }
}

struct AvatarView: View {
    let user: DiscordUser?
    let size: CGFloat
    var fallbackInitials: String = "?"
    @Environment(\.hompPalette) private var palette

    var body: some View {
        if let url = user?.avatarURL(size: Int(size * 2)), user?.avatar != nil {
            AsyncImage(url: url) { phase in
                if let img = phase.image {
                    img.resizable().scaledToFill()
                } else {
                    fallbackCircle
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            fallbackCircle
        }
    }

    private var fallbackCircle: some View {
        let color = avatarTint(for: user?.id ?? fallbackInitials)
        return ZStack {
            Circle().fill(color)
            Text(String((user?.displayName ?? fallbackInitials).prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }

    private func avatarTint(for seed: String) -> Color {
        let paletteColors: [UInt32] = [0x5865F2, 0xE8590C, 0x23A55A, 0xEB459E, 0x3BA5E8, 0xFEE75C]
        let hash = seed.utf8.reduce(0) { ($0 &* 31) &+ Int($1) }
        return Color(hexRGB: paletteColors[abs(hash) % paletteColors.count])
    }
}

extension DiscordChannel: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
