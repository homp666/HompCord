import SwiftUI

struct ChannelsHomeView: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var activeChannel: DiscordChannel?
    @State private var showSearch = false

    private var selectedGuild: DiscordGuild? {
        guard let gid = store.selectedGuildId else { return nil }
        return store.guilds.first { $0.id == gid }
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                // Left server rail
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 10) {
                        dmRailButton
                        Divider()
                            .background(palette.textMuted.opacity(0.3))
                            .padding(.horizontal, 14)

                        ForEach(store.guilds) { guild in
                            guildRailButton(guild)
                        }
                    }
                    .padding(.vertical, 10)
                }
                .frame(width: 68)
                .background(palette.bgTertiary)

                // Right channel / DM list
                VStack(alignment: .leading, spacing: 0) {
                    listHeader
                    Divider().background(palette.bgTertiary)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            if let guild = selectedGuild {
                                guildChannelsList(guild)
                            } else {
                                dmsList
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                    }
                    .background(palette.bgSecondary)
                }
            }
            .background(palette.bgSecondary)
            .navigationBarHidden(true)
            .navigationDestination(isPresented: Binding(
                get: { activeChannel != nil },
                set: { if !$0 { activeChannel = nil } }
            )) {
                if let channel = activeChannel {
                    ChatView(channel: channel)
                }
            }
            .sheet(isPresented: $showSearch) {
                SearchSheet(guildId: store.selectedGuildId, channelId: nil) { _ in }
                    .environmentObject(store)
                    .environment(\.hompPalette, palette)
            }
        }
    }

    private var dmRailButton: some View {
        let selected = store.selectedGuildId == nil
        return Button {
            store.selectedGuildId = nil
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: selected ? 14 : 24, style: .continuous)
                    .fill(selected ? palette.accent : palette.bgPrimary)
                    .frame(width: 46, height: 46)
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(selected ? .white : palette.textNormal)
            }
        }
        .accessibilityLabel("Особисті повідомлення")
    }

    private func guildRailButton(_ guild: DiscordGuild) -> some View {
        let selected = store.selectedGuildId == guild.id
        return Button {
            store.selectedGuildId = guild.id
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: selected ? 14 : 24, style: .continuous)
                    .fill(selected ? palette.accent : palette.bgPrimary)
                    .frame(width: 46, height: 46)
                if let url = guild.iconURL(size: 96) {
                    AsyncImage(url: url) { phase in
                        if let img = phase.image {
                            img.resizable().scaledToFill()
                        } else {
                            Text(guild.initials)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: selected ? 14 : 24, style: .continuous))
                } else {
                    Text(guild.initials)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(selected ? .white : palette.textNormal)
                }
            }
            .overlay(alignment: .leading) {
                if selected {
                    Capsule()
                        .fill(.white)
                        .frame(width: 4, height: 28)
                        .offset(x: -11)
                }
            }
        }
        .accessibilityLabel(guild.name)
    }

    private var listHeader: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(selectedGuild?.name ?? "Повідомлення")
                    .font(.headline.bold())
                    .foregroundStyle(palette.headerPrimary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle()
                        .fill(connectionDotColor)
                        .frame(width: 7, height: 7)
                    Text(subtitleText)
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                }
            }
            Spacer()
            Button {
                showSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(palette.textNormal)
                    .padding(8)
                    .background(palette.inputBg, in: Circle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.bgSecondary)
    }

    private var connectionDotColor: Color {
        switch store.connection {
        case .connected: return Color(hexRGB: 0x23A55A)
        case .connecting: return Color(hexRGB: 0xF0B232)
        default: return Color(hexRGB: 0xF23F43)
        }
    }

    private var subtitleText: String {
        if let g = selectedGuild, store.isPluginEnabled("MemberCount"), let count = g.memberCount {
            return "\(count) учасників" + (store.mode == .demo ? " · Демо" : "")
        }
        switch (store.mode, store.connection) {
        case (.demo, _): return "Демо-режим"
        case (_, .connected): return "Підключено"
        case (_, .connecting): return "Підключення…"
        case (_, .disconnected): return "Перепідключення…"
        default: return "Офлайн"
        }
    }

    @ViewBuilder
    private func guildChannelsList(_ guild: DiscordGuild) -> some View {
        let all = (guild.channels ?? []).sorted { ($0.position ?? 0) < ($1.position ?? 0) }
        let categories = all.filter(\.isCategory)
        let showHidden = store.isPluginEnabled("ShowHiddenChannels")

        let uncategorized = all.filter { !$0.isCategory && $0.parentId == nil }
        ForEach(uncategorized) { ch in
            channelRow(ch, guildId: guild.id, showHidden: showHidden)
        }

        ForEach(categories) { cat in
            let kids = all.filter { $0.parentId == cat.id }
            if !kids.isEmpty {
                Text(cat.displayTitle.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(palette.textMuted)
                    .padding(.top, 14)
                    .padding(.bottom, 4)
                    .padding(.horizontal, 6)

                ForEach(kids) { ch in
                    channelRow(ch, guildId: guild.id, showHidden: showHidden)
                }
            }
        }
    }

    @ViewBuilder
    private func channelRow(_ ch: DiscordChannel, guildId: String, showHidden: Bool) -> some View {
        let hidden = ch.isHiddenForEveryone(guildId: guildId)
        if !hidden || showHidden {
            Button {
                if ch.isVoice {
                    store.toastInfo = "Голосові канали (crates/voice + AVAudioSession) заплановані на етап 2."
                } else if hidden {
                    store.toastInfo = "Канал приховано правами @everyone (показано плагіном ShowHiddenChannels)."
                } else {
                    var full = ch
                    full.guildId = guildId
                    activeChannel = full
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: iconName(for: ch, hidden: hidden))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(hidden ? palette.textMuted.opacity(0.7) : palette.textMuted)
                        .frame(width: 20)
                    Text(ch.displayTitle)
                        .font(.subheadline.weight(store.selectedChannelId == ch.id ? .semibold : .regular))
                        .foregroundStyle(hidden ? palette.textMuted : palette.textNormal)
                        .lineLimit(1)
                    Spacer()
                    if hidden {
                        Image(systemName: "eye.slash")
                            .font(.caption2)
                            .foregroundStyle(palette.textMuted)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(
                    store.selectedChannelId == ch.id ? palette.inputBg : Color.clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
            }
        }
    }

    private func iconName(for ch: DiscordChannel, hidden: Bool) -> String {
        if hidden { return "lock.fill" }
        if ch.isVoice { return "speaker.wave.2.fill" }
        if ch.type == 5 { return "megaphone.fill" }
        if ch.type == 15 || ch.type == 16 { return "text.bubble.fill" }
        return "number"
    }

    private var dmsList: some View {
        ForEach(store.privateChannels) { dm in
            let peer = dm.recipients?.first
            let status = peer.flatMap { store.presences[$0.id]?.status } ?? "offline"
            Button {
                activeChannel = dm
            } label: {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        AvatarView(user: peer, size: 36, fallbackInitials: String(dm.displayTitle.prefix(1)))
                        if dm.type == 1 {
                            Circle()
                                .fill(statusColor(status))
                                .frame(width: 11, height: 11)
                                .overlay(Circle().stroke(palette.bgSecondary, lineWidth: 2))
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(dm.displayTitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.headerPrimary)
                            .lineLimit(1)
                        if let custom = peer.flatMap({ store.presences[$0.id]?.customText }), !custom.isEmpty {
                            Text(custom)
                                .font(.caption2)
                                .foregroundStyle(palette.textMuted)
                                .lineLimit(1)
                        } else if dm.type == 3 {
                            Text("\((dm.recipients?.count ?? 0) + 1) учасників")
                                .font(.caption2)
                                .foregroundStyle(palette.textMuted)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(
                    store.selectedChannelId == dm.id ? palette.inputBg : Color.clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
            }
        }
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
