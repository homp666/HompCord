import SwiftUI

struct ChannelsHomeView: View {
    @Binding var selectedTab: Int
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var active: DiscordChannel?
    @State private var showingMenu = true
    @State private var searching = false
    @State private var collapsed = Set<String>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var guild: DiscordGuild? {
        store.guilds.first { $0.id == store.selectedGuildId }
    }

    private var channels: [DiscordChannel] {
        guard let id = store.selectedGuildId else { return store.privateChannels }
        return (guild?.channels ?? [])
            .filter { ($0.isTextLike || $0.isVoice || $0.isCategory) && ($0.visible ?? !$0.isHiddenForEveryone(guildId: id)) }
            .sorted { ($0.position ?? 0) < ($1.position ?? 0) }
    }

    private var snapshot: MobileSnapshot {
        let all = channels
        let groups = all.filter(\.isCategory)
        let ids = Set(groups.map(\.id))
        let children = Dictionary(grouping: all.filter { !$0.isCategory }) { channel in
            channel.parentId.flatMap { ids.contains($0) ? $0 : nil } ?? ""
        }
        func row(_ c: DiscordChannel) -> MobileRow {
            MobileRow(id: c.id, title: c.displayTitle, kind: collapsed.contains(c.id) ? -4 : c.type)
        }
        var rows = (children[""] ?? []).map(row)
        for group in groups {
            guard let items = children[group.id] else { continue }
            rows.append(row(group))
            if !collapsed.contains(group.id) { rows.append(contentsOf: items.map(row)) }
        }
        return MobileSnapshot(home: true, title: guild?.name ?? "Особисті повідомлення",
                              selected: store.selectedGuildId ?? "", active: active?.id ?? "",
                              channels: rows, background: palette.bgSecondary.packedRGB,
                              foreground: palette.textNormal.packedRGB, muted: palette.textMuted.packedRGB)
    }

    var body: some View {
        GeometryReader { bounds in
            let wide = bounds.size.width >= 720
            let panel = wide ? CGFloat(300) : bounds.size.width
            // Keep the chat at a stable origin while the keyboard is dismissed.
            // Moving a lazy message list outside its viewport can cause SwiftUI
            // to continuously recalculate the visible rows.
            ZStack(alignment: .leading) {
                if let active {
                    ChatView(channel: active, revealChannels: wide ? nil : { showingMenu = true }, split: wide, draft: store.draft(for: active.id))
                        .id(active.id)
                        .padding(.leading, wide ? panel : 0)
                        .accessibilityHidden(!wide && showingMenu)
                        .allowsHitTesting(wide || !showingMenu)
                } else if wide {
                    Text("Вибери канал").foregroundStyle(palette.textMuted)
                        .frame(maxWidth: .infinity).padding(.leading, panel)
                }
                if wide || showingMenu {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            servers
                            Divider()
                            RustSurface(snapshot: snapshot, action: handle)
                        }
                        account
                    }
                    .frame(width: panel)
                    .background(palette.bgSecondary)
                    .transition(reduceMotion ? .identity : .move(edge: .leading))
                    .zIndex(1)
                }
            }
            .frame(width: bounds.size.width, height: bounds.size.height, alignment: .leading)
            .contentShape(Rectangle())
            .onChange(of: showingMenu) { visible in
                if visible { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 24, coordinateSpace: .named("workspace")).onEnded { value in
                let dx = value.translation.width
                guard !wide, active != nil, abs(dx) > 60, abs(dx) > 2 * abs(value.translation.height) else { return }
                if dx > 0 && value.startLocation.x < 48 { showingMenu = true }
                if dx < 0 && showingMenu {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showingMenu = false }
                }
            })
        }
        .coordinateSpace(name: "workspace")
        .clipped()
        .background(palette.bgSecondary.ignoresSafeArea())
        .sheet(isPresented: $searching) {
            SearchSheet(guildId: store.selectedGuildId, channelId: nil) { message in
                searching = false
                open(message.channelId)
            }
        }
        .task(id: guild?.channels?.count) {
            guard store.mode == .demo, guild != nil, active == nil else { return }
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--channels") { return }
            if ProcessInfo.processInfo.arguments.contains("--demo-dm"), let dm = store.privateChannels.first {
                store.selectedGuildId = nil
                active = dm
                showingMenu = false
                return
            }
            #endif
            if let first = channels.first(where: { $0.isTextLike }) { open(first.id) }
        }
    }

    private var servers: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 8) {
                server(nil)
                Divider().frame(width: 34)
                ForEach(store.guilds) { server($0) }
            }.padding(.vertical, 8)
        }.frame(width: 68).background(palette.bgTertiary)
    }

    private func server(_ item: DiscordGuild?) -> some View {
        let selected = item?.id == store.selectedGuildId
        let radius: CGFloat = selected ? 13 : 21
        return Button {
            store.selectedGuildId = item?.id
        } label: {
            ZStack {
                if let item {
                    RoundedRectangle(cornerRadius: radius).fill(selected ? palette.accent : palette.bgFloating)
                    Text(item.initials)
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(palette.headerPrimary)
                    if let url = item.iconURL(size: 128), store.mode != .demo {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: { Color.clear }
                    }
                } else {
                    Image.hompMark.resizable().scaledToFit()
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .frame(width: 68)
            .overlay(alignment: .leading) {
                if selected { Capsule().fill(palette.headerPrimary).frame(width: 4, height: 32) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item?.name ?? "Особисті повідомлення")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var account: some View {
        HStack(spacing: 10) {
            AvatarView(user: store.currentUser, size: 36)
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(statusColor(store.connection == .connected ? store.myStatus : "offline"))
                        .frame(width: 12, height: 12).overlay(Circle().stroke(palette.bgCard, lineWidth: 2))
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(store.currentUser?.displayName ?? "HompCord").font(.subheadline.bold())
                Text(store.mode == .demo ? "Демо" : (store.myCustomText.isEmpty ? "Discord" : store.myCustomText)).font(.caption).foregroundStyle(palette.textMuted)
            }.lineLimit(1)
            Spacer()
            Button { selectedTab = 1 } label: { DesktopIcon("\u{F100C}", "Друзі") }
            Button { selectedTab = 3 } label: { DesktopIcon("\u{E713}", "Налаштування") }
        }
        .foregroundStyle(palette.textNormal)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(palette.bgCard, in: RoundedRectangle(cornerRadius: 10))
        .padding(8)
    }

    private func handle(_ action: String) {
        if action == "search" { searching = true }
        if action.hasPrefix("category:") {
            let id = String(action.dropFirst(9))
            if !collapsed.insert(id).inserted { collapsed.remove(id) }
        }
        if action.hasPrefix("channel:") { open(String(action.dropFirst(8))) }
    }

    private func open(_ id: String) {
        guard var channel = channels.first(where: { $0.id == id && !$0.isCategory }) else { return }
        if channel.isVoice {
            channel.guildId = store.selectedGuildId
            store.offerCall(channel)
            return
        }
        channel.guildId = store.selectedGuildId
        active = channel
        showingMenu = false
    }
}

struct AvatarView: View {
    let user: DiscordUser?
    let size: CGFloat
    var fallbackInitials: String = "?"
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
        let colors: [UInt32] = [0x5865F2, 0x757E8A, 0x3BA55C, 0xFAA61A, 0xED4245, 0xEB459F]
        let color = Color(hexRGB: colors[user?.defaultAvatarIndex ?? 1])
        return ZStack {
            Circle().fill(color)
            if user != nil {
                // Use the bundled mark offline, including in demo mode.
                Color.white.mask {
                    Image.hompMark.resizable().scaledToFit()
                        .saturation(0).contrast(6).luminanceToAlpha()
                        .clipShape(Circle().inset(by: size * 0.065))
                }
            } else {
                Text(String(fallbackInitials.prefix(1)).uppercased())
                    .font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

extension DiscordChannel: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
