import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    let channel: DiscordChannel
    var revealChannels: (() -> Void)? = nil
    var split = false
    @Environment(\.dismiss) private var dismiss

    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette

    @State private var draftText = ""
    @State private var replyingTo: DiscordMessage?
    @State private var replyMention = true
    @State private var editingMessage: DiscordMessage?
    @State private var stagedAttachments: [StagedFile] = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showDocPicker = false
    @State private var showPins = false
    @State private var showSearch = false
    @State private var showMembers = false
    @State private var isSending = false
    @State private var lastTypingSent: Date = .distantPast
    @State private var revealedSpoilers: Set<String> = []
    @State private var quickReactTarget: DiscordMessage?

    struct StagedFile: Identifiable {
        let id = UUID()
        let filename: String
        let localURL: URL
    }

    private var messages: [DiscordMessage] {
        let raw = store.messagesByChannel[channel.id] ?? []
        if store.isPluginEnabled("NoBlockedMessages") {
            return raw.filter { !store.isUserBlocked($0.author.id) }
        }
        return raw
    }

    private var userNames: [String: String] {
        store.userNamesMap()
    }

    var body: some View {
        VStack(spacing: 0) {
            channelHeader
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        if store.loadingChannels.contains(channel.id) && messages.isEmpty {
                            ProgressView("Завантаження повідомлень…")
                                .padding(.top, 40)
                                .frame(maxWidth: .infinity)
                        } else if messages.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: channel.isDM ? "bubble.left" : "number")
                                    .font(.largeTitle)
                                    .foregroundStyle(palette.textMuted)
                                Text("Початок каналу \(channel.displayTitle)")
                                    .font(.headline)
                                    .foregroundStyle(palette.headerPrimary)
                                if let topic = channel.topic, !topic.isEmpty {
                                    Text(topic)
                                        .font(.caption)
                                        .foregroundStyle(palette.textMuted)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                        }

                        ForEach(Array(messages.enumerated()), id: \.element.id) { idx, msg in
                            let prev = idx > 0 ? messages[idx - 1] : nil
                            let compact = prev != nil
                                && prev?.author.id == msg.author.id
                                && msg.referencedMessage == nil
                                && prev?.isDeletedByLogger == msg.isDeletedByLogger

                            MessageRowView(
                                message: msg,
                                compact: compact,
                                userNames: userNames,
                                spoilerRevealed: revealedSpoilers.contains(msg.id),
                                onToggleSpoiler: {
                                    if revealedSpoilers.contains(msg.id) {
                                        revealedSpoilers.remove(msg.id)
                                    } else {
                                        revealedSpoilers.insert(msg.id)
                                    }
                                },
                                onReply: {
                                    editingMessage = nil
                                    replyingTo = msg
                                    replyMention = store.shouldReplyMention(channelId: channel.id, authorId: msg.author.id)
                                },
                                onEdit: {
                                    replyingTo = nil
                                    editingMessage = msg
                                    draftText = msg.content
                                },
                                onReactPrompt: {
                                    quickReactTarget = msg
                                }
                            )
                            .id(msg.id)
                        }
                    }
                    .padding(.vertical, 10)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.last?.id) { lastId in
                    if let lastId {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
                    }
                }
                .onAppear {
                    if let lastId = messages.last?.id {
                        proxy.scrollTo(lastId, anchor: .bottom)
                    }
                }
            }

            if let typingSet = store.typingUsers[channel.id], !typingSet.isEmpty {
                HStack(spacing: 6) {
                    ProgressView().scaleEffect(0.65)
                    let names = typingSet.compactMap { userNames[$0] }.joined(separator: ", ")
                    Text("\(names.isEmpty ? "Хтось" : names) друкує…")
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(palette.bgPrimary)
            }

            composerBar
        }
        .background(StudioBackground())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            store.loadChannel(channel)
        }
        .onChange(of: photoItems) { items in
            Task { await handlePickedPhotos(items) }
        }
        .fileImporter(
            isPresented: $showDocPicker,
            allowedContentTypes: [.data],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                for url in urls.prefix(max(0, 10 - stagedAttachments.count)) {
                    guard url.startAccessingSecurityScopedResource() else { continue }
                    defer { url.stopAccessingSecurityScopedResource() }
                    if let data = try? Data(contentsOf: url),
                       let staged = try? ProtectedStorage.stageUpload(data: data, filename: url.lastPathComponent) {
                        stagedAttachments.append(StagedFile(filename: url.lastPathComponent, localURL: staged))
                    }
                }
            }
        }
        .sheet(isPresented: $showPins) {
            PinnedMessagesSheet(channelId: channel.id)
                .environmentObject(store)
                .environment(\.hompPalette, palette)
        }
        .sheet(isPresented: $showSearch) {
            SearchSheet(guildId: channel.guildId, channelId: channel.id) { _ in }
                .environmentObject(store)
                .environment(\.hompPalette, palette)
        }
        .sheet(isPresented: $showMembers) {
            MembersSheet(guildId: channel.guildId)
                .environmentObject(store)
                .environment(\.hompPalette, palette)
        }
        .confirmationDialog(
            "Додати реакцію",
            isPresented: Binding(get: { quickReactTarget != nil }, set: { if !$0 { quickReactTarget = nil } }),
            titleVisibility: .visible
        ) {
            if let target = quickReactTarget {
                ForEach(["👍", "❤️", "😂", "🔥", "✨", "🎉", "👀"], id: \.self) { emoji in
                    Button(emoji) {
                        Task { await store.toggleReaction(on: target, emoji: ReactionEmoji(name: emoji)) }
                    }
                }
            }
            Button("Скасувати", role: .cancel) {}
        }
    }

    private var channelHeader: some View {
        HStack(spacing: 0) {
            if !split {
                Button {
                    if let revealChannels { revealChannels() } else { dismiss() }
                } label: { DesktopIcon("\u{E72B}", "Назад") }
                .accessibilityIdentifier("chat.back")
            }
            Text(channel.isDM ? "\u{F102A}" : channel.isVoice ? "\u{F1010}" : "\u{F1001}")
                .font(.custom("lucide", fixedSize: 20))
                .padding(.leading, split ? 14 : 0).accessibilityHidden(true)
            Text(channel.displayTitle).font(.headline).foregroundStyle(palette.headerPrimary)
                .lineLimit(1).padding(.leading, 6)
            Spacer(minLength: 0)
            Button { showPins = true } label: { DesktopIcon("\u{E718}", "Закріплені") }
            if channel.guildId != nil {
                Button { showMembers = true } label: { DesktopIcon("\u{E716}", "Учасники") }
            }
            Button { showSearch = true } label: { DesktopIcon("\u{E721}", "Пошук") }
        }
        .foregroundStyle(palette.textMuted)
        .frame(height: 52).background(palette.bgPrimary)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var composerBar: some View {
        VStack(spacing: 6) {
            if let reply = replyingTo {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.caption)
                        .foregroundStyle(palette.accent)
                    Text("Відповідь \(reply.displayName)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.textNormal)
                    Spacer()
                    Button {
                        replyMention.toggle()
                    } label: {
                        Text(replyMention ? "@ ВКЛ" : "@ ВИМК")
                            .font(.caption2.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(replyMention ? palette.accent.opacity(0.25) : palette.inputBg, in: Capsule())
                            .foregroundStyle(replyMention ? palette.accent : palette.textMuted)
                    }
                    Button { replyingTo = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(palette.textMuted)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
            }

            if editingMessage != nil {
                HStack(spacing: 8) {
                    Image(systemName: "pencil")
                        .font(.caption)
                        .foregroundStyle(palette.accent)
                    Text("Редагування повідомлення")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.textNormal)
                    Spacer()
                    Button {
                        editingMessage = nil
                        draftText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(palette.textMuted)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
            }

            if !stagedAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(stagedAttachments) { item in
                            HStack(spacing: 6) {
                                Image(systemName: "paperclip")
                                    .font(.caption)
                                Text(item.filename)
                                    .font(.caption)
                                    .lineLimit(1)
                                Button {
                                    stagedAttachments.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(palette.textMuted)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.inputBg, in: Capsule())
                            .foregroundStyle(palette.textNormal)
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }

            HStack(alignment: .bottom, spacing: 0) {
                Menu {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 10, matching: .images) {
                        Label("Фото з галереї", systemImage: "photo.on.rectangle")
                    }
                    Button {
                        showDocPicker = true
                    } label: {
                        Label("Вибрати файл", systemImage: "doc")
                    }
                } label: {
                    DesktopIcon("\u{E710}", "Додати вкладення").foregroundStyle(palette.textMuted)
                }

                TextField(
                    channel.isDM ? "Написати \(channel.displayTitle)…" : "Написати в #\(channel.displayTitle)…",
                    text: $draftText,
                    axis: .vertical
                )
                .accessibilityIdentifier("chat.draft")
                .lineLimit(1...5)
                .font(.callout)
                .padding(.vertical, 11)
                .foregroundStyle(palette.textNormal)
                .onChange(of: draftText) { newValue in
                    if store.mode == .live && !newValue.isEmpty && Date().timeIntervalSince(lastTypingSent) > 6 {
                        lastTypingSent = Date()
                        store.triggerTyping(channelId: channel.id)
                    }
                }

                Menu {
                    ForEach(["👍","❤️","😂","🎉","🔥","👀","✨","🙂"], id: \.self) { emoji in
                        Button(emoji) { draftText.append(emoji) }
                    }
                } label: {
                    DesktopIcon("\u{E76E}", "Емодзі").foregroundStyle(palette.textMuted)
                }
                // Keep the text field width stable when a draft becomes sendable.
                Button { Task { await submit() } } label: {
                    Image(systemName: editingMessage != nil ? "checkmark" : "paperplane.fill")
                        .frame(width: 44, height: 44)
                        .foregroundStyle(canSend ? palette.accent : palette.textMuted.opacity(0.5))
                }
                .accessibilityLabel("Надіслати")
                .disabled(!canSend || isSending)
            }
            .padding(.vertical, 3)
            .background(palette.inputBg, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.textMuted.opacity(0.12)))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
    }

    private var canSend: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !stagedAttachments.isEmpty
    }

    private func submit() async {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend else { return }
        isSending = true
        defer { isSending = false }

        if let edit = editingMessage {
            editingMessage = nil
            draftText = ""
            await store.editMessage(edit, newContent: text)
            return
        }

        let uploads = stagedAttachments.map {
            HompCoreBridge.AttachmentUpload(path: $0.localURL.path, filename: $0.filename, description: nil)
        }
        let reply = replyingTo
        let ping = replyMention
        draftText = ""
        replyingTo = nil
        stagedAttachments = []

        let ok = await store.sendMessage(
            channelId: channel.id,
            content: text,
            replyTo: reply,
            replyMention: ping,
            attachments: uploads
        )
        if ok {
            ProtectedStorage.clearStagedUploads()
        }
    }

    private func handlePickedPhotos(_ items: [PhotosPickerItem]) async {
        for item in items.prefix(max(0, 10 - stagedAttachments.count)) {
            if let data = try? await item.loadTransferable(type: Data.self) {
                let filename = "photo-\(Int(Date().timeIntervalSince1970))-\(stagedAttachments.count).jpg"
                if let url = try? ProtectedStorage.stageUpload(data: data, filename: filename) {
                    stagedAttachments.append(StagedFile(filename: filename, localURL: url))
                }
            }
        }
        photoItems = []
    }
}

private struct PinnedMessagesSheet: View {
    let channelId: String
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var pins: [DiscordMessage] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            List {
                if !loaded {
                    ProgressView().frame(maxWidth: .infinity)
                } else if pins.isEmpty {
                    Text("Закріплених повідомлень немає.")
                        .foregroundStyle(palette.textMuted)
                } else {
                    ForEach(pins) { msg in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(msg.displayName)
                                .font(.subheadline.bold())
                                .foregroundStyle(palette.headerPrimary)
                            Text(msg.content)
                                .font(.subheadline)
                                .foregroundStyle(palette.textNormal)
                        }
                        .listRowBackground(palette.bgCard)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bgPrimary)
            .navigationTitle("Закріплені")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .task {
                pins = (try? await HompCoreBridge.shared.fetchPins(channelId: channelId)) ?? []
                loaded = true
            }
        }
    }
}

private struct MembersSheet: View {
    let guildId: String?
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    private var members: [GuildMemberLite] {
        guard let gid = guildId, let guild = store.guilds.first(where: { $0.id == gid }) else { return [] }
        return guild.members ?? []
    }

    var body: some View {
        NavigationStack {
            List(members.indices, id: \.self) { idx in
                let m = members[idx]
                let user = m.user ?? m.userId.flatMap { store.usersById[$0] }
                let status = user.flatMap { store.presences[$0.id]?.status } ?? "offline"
                Button {
                    if let uid = user?.id {
                        dismiss()
                        store.activeProfileRequest = .init(userId: uid, guildId: guildId)
                    }
                } label: {
                    HStack(spacing: 10) {
                        ZStack(alignment: .bottomTrailing) {
                            AvatarView(user: user, size: 34)
                            Circle()
                                .fill(statusColor(status))
                                .frame(width: 10, height: 10)
                                .overlay(Circle().stroke(palette.bgCard, lineWidth: 1.5))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.nick ?? user?.displayName ?? "Користувач")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(palette.headerPrimary)
                            if let custom = user.flatMap({ store.presences[$0.id]?.customText }), !custom.isEmpty {
                                Text(custom).font(.caption2).foregroundStyle(palette.textMuted)
                            }
                        }
                    }
                }
                .listRowBackground(palette.bgCard)
            }
            .scrollContentBackground(.hidden)
            .background(palette.bgPrimary)
            .navigationTitle("Учасники")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}
