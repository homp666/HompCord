import SwiftUI

struct MessageRowView: View {
    @AppStorage("chat.tags") private var showTags = true
    @AppStorage("chat.timestamps") private var showTime = true
    let message: DiscordMessage
    let compact: Bool
    let userNames: [String: String]
    let spoilerRevealed: Bool
    let onToggleSpoiler: () -> Void
    let onReply: () -> Void
    let onEdit: () -> Void
    let onReactPrompt: () -> Void

    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette

    private var isMine: Bool {
        message.author.id == store.currentUser?.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let ref = message.referencedMessage?.value {
                HStack(spacing: 6) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                    Text(ref.displayName)
                        .font(.caption2.bold())
                        .foregroundStyle(palette.textNormal)
                    Text(ref.content)
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(1)
                }
                .padding(.leading, 52)
            }

            HStack(alignment: .top, spacing: 12) {
                if compact {
                    Spacer().frame(width: 40)
                } else {
                    Button {
                        store.activeProfileRequest = .init(userId: message.author.id, guildId: message.guildId)
                    } label: {
                        AvatarView(user: message.author, size: 40)
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 2) {
                    if !compact {
                        HStack(spacing: 6) {
                            Button {
                                store.activeProfileRequest = .init(userId: message.author.id, guildId: message.guildId)
                            } label: {
                                Text(message.displayName).lineLimit(1)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(store.roleColor(for: message) ?? palette.headerPrimary)
                            }
                            .buttonStyle(.plain)

                            if showTags, let tag = message.author.serverTag {
                                Text(tag).font(.system(size: 10, weight: .medium)).lineLimit(1)
                                    .foregroundStyle(palette.textNormal)
                                    .padding(.horizontal, 4).padding(.vertical, 2)
                                    .background(palette.textMuted.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                            }
                            if message.author.isBot {
                                Text("APP")
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(.white)
                            }
                            if message.isPinned {
                                Image(systemName: "pin.fill")
                                    .font(.caption2)
                                    .foregroundStyle(palette.textMuted)
                            }
                            if showTime {
                                Text(MarkdownRenderer.formatTimestamp(message.timestamp))
                                    .font(.caption2)
                                    .foregroundStyle(palette.textMuted)
                            }
                        }
                    }

                    if !message.content.isEmpty {
                        Text(MarkdownRenderer.render(
                            message.content,
                            palette: palette,
                            revealSpoilers: spoilerRevealed,
                            userNames: userNames
                        ))
                        .font(.callout)
                        .foregroundStyle(message.isDeletedByLogger ? palette.danger.opacity(0.9) : palette.textNormal)
                        .textSelection(.enabled)
                        .onTapGesture {
                            if MarkdownRenderer.containsSpoiler(message.content) {
                                onToggleSpoiler()
                            }
                        }

                        if message.isEdited && !message.isDeletedByLogger {
                            Text("(змінено)")
                                .font(.caption2)
                                .foregroundStyle(palette.textMuted)
                        }
                    }

                    if message.isDeletedByLogger {
                        Label("Видалено (збережено MessageLogger)", systemImage: "trash.slash")
                            .font(.caption2.bold())
                            .foregroundStyle(palette.danger)
                    }

                    if let edits = message.meta?.editHistory, !edits.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(edits.indices, id: \.self) { i in
                                Text("До редагування: \(edits[i].content)")
                                    .font(.caption2)
                                    .foregroundStyle(palette.textMuted)
                                    .italic()
                            }
                        }
                        .padding(.leading, 8)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(palette.textMuted.opacity(0.4)).frame(width: 2)
                        }
                    }

                    // Attachments
                    if let attachments = message.attachments, !attachments.isEmpty {
                        ForEach(attachments) { att in
                            if att.isImage, let url = att.displayURL {
                                Button {
                                    store.activeImageURL = url
                                } label: {
                                    AsyncImage(url: url) { phase in
                                        switch phase {
                                        case .success(let img):
                                            img.resizable()
                                                .scaledToFit()
                                                .frame(maxWidth: 260, maxHeight: 280)
                                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                        case .failure:
                                            attachmentChip(att)
                                        default:
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(palette.inputBg)
                                                .frame(width: 180, height: 120)
                                                .overlay(ProgressView())
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            } else {
                                attachmentChip(att)
                            }
                        }
                    }

                    // Embeds
                    if let embeds = message.embeds, !embeds.isEmpty {
                        ForEach(embeds.indices, id: \.self) { idx in
                            embedCard(embeds[idx])
                        }
                    }

                    // Stickers
                    if let stickers = message.stickerItems, !stickers.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(stickers) { st in
                                Label(st.name, systemImage: "face.smiling")
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(palette.inputBg, in: RoundedRectangle(cornerRadius: 8))
                                    .foregroundStyle(palette.textNormal)
                            }
                        }
                    }

                    // Reactions
                    if let reactions = message.reactions, !reactions.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(reactions.indices, id: \.self) { idx in
                                    let r = reactions[idx]
                                    Button {
                                        Task { await store.toggleReaction(on: message, emoji: r.emoji) }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(r.emoji.displayText)
                                                .font(.callout)
                                            Text("\(r.count)")
                                                .font(.caption.bold())
                                                .foregroundStyle(r.me ? palette.accent : palette.textNormal)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            r.me ? palette.accent.opacity(0.22) : palette.bgCard,
                                            in: RoundedRectangle(cornerRadius: 8)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(r.me ? palette.accent : palette.inputBg, lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer(minLength: 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 0 : 7)
        .contentShape(Rectangle())
        .contextMenu {
            Button { onReply() } label: {
                Label("Відповісти", systemImage: "arrowshape.turn.up.left")
            }
            Button { onReactPrompt() } label: {
                Label("Додати реакцію", systemImage: "face.smiling")
            }
            if isMine && !message.isDeletedByLogger {
                Button { onEdit() } label: {
                    Label("Редагувати", systemImage: "pencil")
                }
            }
            Button {
                Task { await store.setPinned(message, pinned: !message.isPinned) }
            } label: {
                Label(message.isPinned ? "Відкріпити" : "Закріпити", systemImage: "pin")
            }
            Button {
                UIPasteboard.general.string = message.content
            } label: {
                Label("Копіювати текст", systemImage: "doc.on.doc")
            }
            Button {
                let guild = message.guildId ?? "@me"
                UIPasteboard.general.string = "https://discord.com/channels/\(guild)/\(message.channelId)/\(message.id)"
            } label: {
                Label("Копіювати посилання", systemImage: "link")
            }

            let pluginActions = store.pluginActions(for: message)
            if !pluginActions.isEmpty {
                Divider()
                ForEach(pluginActions) { act in
                    Button(role: act.danger ? .destructive : nil) {
                        store.runPluginAction(act, on: message)
                    } label: {
                        Label(act.label, systemImage: act.icon == "translate" ? "globe" : "puzzlepiece.extension")
                    }
                }
            }

            if isMine {
                Divider()
                Button(role: .destructive) {
                    Task { await store.deleteMessage(message) }
                } label: {
                    Label("Видалити", systemImage: "trash")
                }
            }
        }
    }

    private func attachmentChip(_ att: MessageAttachment) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.fill")
                .foregroundStyle(palette.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(att.filename)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.textLink)
                    .lineLimit(1)
                if let size = att.size {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                }
            }
        }
        .padding(10)
        .background(palette.bgCard, in: RoundedRectangle(cornerRadius: 10))
        .onTapGesture {
            if let url = att.displayURL {
                UIApplication.shared.open(url)
            }
        }
    }

    private func embedCard(_ embed: MessageEmbed) -> some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(embed.color.map { Color(hexRGB: $0) } ?? palette.accent)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 5) {
                if let provider = embed.provider?.name, !provider.isEmpty {
                    Text(provider)
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                }
                if let author = embed.author?.name, !author.isEmpty {
                    Text(author)
                        .font(.caption.bold())
                        .foregroundStyle(palette.headerPrimary)
                }
                if let title = embed.title, !title.isEmpty {
                    Text(title)
                        .font(.subheadline.bold())
                        .foregroundStyle(embed.url != nil ? palette.textLink : palette.headerPrimary)
                }
                if let desc = embed.description, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(palette.textNormal)
                        .lineLimit(4)
                }
                if let thumb = embed.thumbnail?.safeURL {
                    ZStack {
                        AsyncImage(url: thumb) { phase in
                            if let img = phase.image {
                                img.resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: 250, maxHeight: 145)
                                    .clipped()
                            } else {
                                Color.black.opacity(0.25).frame(width: 240, height: 135)
                            }
                        }
                        if embed.embedPlayerURL != nil {
                            Circle()
                                .fill(.black.opacity(0.65))
                                .frame(width: 48, height: 48)
                                .overlay(Image(systemName: "play.fill").font(.title3).foregroundStyle(.white))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .onTapGesture {
                        if let player = embed.embedPlayerURL {
                            store.activeEmbedURL = player
                        } else {
                            store.activeImageURL = thumb
                        }
                    }
                }
                if let player = embed.embedPlayerURL, embed.thumbnail == nil {
                    Button {
                        store.activeEmbedURL = player
                    } label: {
                        Label("Відтворити плеєр", systemImage: "play.circle.fill")
                            .font(.caption.bold())
                    }
                }
            }
            .padding(10)
        }
        .background(palette.bgCard, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
