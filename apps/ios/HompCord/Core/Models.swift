import Foundation

// MARK: - Discord Core Models

struct DiscordUser: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var username: String
    var globalName: String?
    var avatar: String?
    var discriminator: String?
    var bot: Bool?
    var system: Bool?
    var premiumType: Int?
    var banner: String?
    var publicFlags: UInt64?
    var primaryGuild: ServerTag?
    var clan: ServerTag?

    struct ServerTag: Codable, Hashable {
        var tag: String?
        var identityEnabled: Bool?
        enum CodingKeys: String, CodingKey {
            case tag
            case identityEnabled = "identity_enabled"
        }
    }
    var serverTag: String? {
        guard let guild = primaryGuild ?? clan, guild.identityEnabled != false,
              let tag = guild.tag, !tag.isEmpty else { return nil }
        return tag
    }

    enum CodingKeys: String, CodingKey {
        case id, username, avatar, discriminator, bot, system
        case globalName = "global_name"
        case premiumType = "premium_type"
        case banner
        case publicFlags = "public_flags"
        case primaryGuild = "primary_guild"
        case clan
    }

    var displayName: String {
        if let g = globalName, !g.isEmpty { return g }
        return username
    }

    var isBot: Bool { bot ?? false }
    var isSystem: Bool { system ?? false }

    func avatarURL(size: Int = 96) -> URL? {
        if let hash = avatar, !hash.isEmpty {
            let ext = hash.hasPrefix("a_") ? "gif" : "png"
            return URL(string: "https://cdn.discordapp.com/avatars/\(id)/\(hash).\(ext)?size=\(size)")
        }
        return URL(string: "https://cdn.discordapp.com/embed/avatars/\(defaultAvatarIndex).png")
    }

    var defaultAvatarIndex: Int {
        if let disc = discriminator, let num = UInt64(disc), num != 0 {
            return Int(num % 5)
        }
        return Int(((UInt64(id) ?? 0) >> 22) % 6)
    }
}

struct DiscordRole: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var color: UInt32?
    var position: Int?
    var permissions: String?
    var unicodeEmoji: String?

    enum CodingKeys: String, CodingKey {
        case id, name, color, position, permissions
        case unicodeEmoji = "unicode_emoji"
    }

    var permissionBits: UInt64 {
        UInt64(permissions ?? "0") ?? 0
    }
}

struct PermissionOverwrite: Codable, Equatable {
    var id: String
    var allow: String?
    var deny: String?

    var denyBits: UInt64 { UInt64(deny ?? "0") ?? 0 }
    var allowBits: UInt64 { UInt64(allow ?? "0") ?? 0 }
}

struct DiscordChannel: Codable, Identifiable, Equatable {
    var id: String
    var type: Int
    var guildId: String?
    var name: String?
    var topic: String?
    var position: Int?
    var parentId: String?
    var recipients: [DiscordUser]?
    var lastMessageId: String?
    var visible: Bool?
    var permissionOverwrites: [PermissionOverwrite]?

    enum CodingKeys: String, CodingKey {
        case id, type, name, topic, position, recipients
        case guildId = "guild_id"
        case parentId = "parent_id"
        case lastMessageId = "last_message_id"
        case visible = "homp_visible"
        case permissionOverwrites = "permission_overwrites"
    }

    var isCategory: Bool { type == 4 }
    var isVoice: Bool { type == 2 || type == 13 }
    var isDM: Bool { type == 1 || type == 3 }
    var isTextLike: Bool { type == 0 || type == 1 || type == 3 || type == 5 || type == 10 || type == 11 || type == 12 || type == 15 || type == 16 }

    var displayTitle: String {
        if let name, !name.isEmpty { return name }
        if let recipients, !recipients.isEmpty {
            return recipients.map(\.displayName).joined(separator: ", ")
        }
        return "Канал"
    }

    func isHiddenForEveryone(guildId: String) -> Bool {
        let viewBit: UInt64 = 1 << 10
        guard let overwrites = permissionOverwrites else { return false }
        return overwrites.contains { ow in
            ow.id == guildId && (ow.denyBits & viewBit) != 0
        }
    }
}

struct GuildMemberLite: Codable, Equatable {
    var user: DiscordUser?
    var userId: String?
    var nick: String?
    var roles: [String]?

    enum CodingKeys: String, CodingKey {
        case user, nick, roles
        case userId = "user_id"
    }
}

struct DiscordGuild: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var icon: String?
    var ownerId: String?
    var boostLevel: Int?
    var boosts: Int?
    var memberCount: Int?
    var roles: [DiscordRole]?
    var channels: [DiscordChannel]?
    var members: [GuildMemberLite]?

    enum CodingKeys: String, CodingKey {
        case id, name, icon, roles, channels, members
        case ownerId = "owner_id"
        case boostLevel = "premium_tier"
        case boosts = "premium_subscription_count"
        case memberCount = "member_count"
    }

    func iconURL(size: Int = 96) -> URL? {
        guard let hash = icon, !hash.isEmpty else { return nil }
        return URL(string: "https://cdn.discordapp.com/icons/\(id)/\(hash).png?size=\(size)")
    }

    var initials: String {
        let words = name.split(separator: " ")
        if words.count >= 2 {
            return String(words[0].prefix(1) + words[1].prefix(1)).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }
}

struct MessageAttachment: Codable, Identifiable, Equatable {
    var id: String
    var filename: String
    var url: String
    var proxyUrl: String?
    var contentType: String?
    var width: Int?
    var height: Int?
    var size: UInt64?
    var description: String?

    enum CodingKeys: String, CodingKey {
        case id, filename, url, width, height, size, description
        case proxyUrl = "proxy_url"
        case contentType = "content_type"
    }

    var isImage: Bool {
        if let ct = contentType, ct.hasPrefix("image/") { return true }
        let lower = filename.lowercased()
        return [".png", ".jpg", ".jpeg", ".gif", ".webp"].contains { lower.hasSuffix($0) }
    }

    var displayURL: URL? {
        if let p = proxyUrl, let u = URL(string: p), u.scheme == "https" { return u }
        guard let u = URL(string: url), u.scheme == "https" else { return nil }
        return u
    }
}

struct EmbedMediaItem: Codable, Equatable {
    var url: String
    var proxyUrl: String?
    var width: Int?
    var height: Int?

    enum CodingKeys: String, CodingKey {
        case url, width, height
        case proxyUrl = "proxy_url"
    }

    var safeURL: URL? {
        if let p = proxyUrl, let u = URL(string: p), u.scheme == "https" { return u }
        guard let u = URL(string: url), u.scheme == "https" else { return nil }
        return u
    }
}

struct EmbedNamedItem: Codable, Equatable {
    var name: String
    var url: String?
}

struct EmbedFieldItem: Codable, Equatable {
    var name: String
    var value: String
    var inline: Bool?
}

struct MessageEmbed: Codable, Equatable {
    var type: String?
    var title: String?
    var description: String?
    var url: String?
    var color: UInt32?
    var author: EmbedNamedItem?
    var provider: EmbedNamedItem?
    var image: EmbedMediaItem?
    var thumbnail: EmbedMediaItem?
    var video: EmbedMediaItem?
    var fields: [EmbedFieldItem]?

    var embedPlayerURL: URL? {
        guard let raw = video?.url, let url = URL(string: raw), url.scheme == "https",
              let host = url.host?.lowercased() else { return nil }
        let allowed = [
            "youtube.com", "www.youtube.com",
            "youtube-nocookie.com", "www.youtube-nocookie.com",
            "player.twitch.tv", "clips.twitch.tv",
            "tiktok.com", "www.tiktok.com",
            "w.soundcloud.com",
            "player.vimeo.com",
            "streamable.com",
            "open.spotify.com",
            "embed.music.apple.com"
        ]
        if allowed.contains(host) { return url }
        return nil
    }
}

struct ReactionEmoji: Codable, Equatable, Hashable {
    var id: String?
    var name: String?
    var animated: Bool?

    var displayText: String {
        if let name, !name.isEmpty { return name }
        return "❓"
    }

    func matches(_ other: ReactionEmoji) -> Bool {
        if let a = id, let b = other.id { return a == b }
        if id == nil && other.id == nil { return name == other.name }
        return false
    }
}

struct MessageReaction: Codable, Equatable {
    var count: Int
    var me: Bool
    var emoji: ReactionEmoji
}

struct PastEditRecord: Codable, Equatable {
    var content: String
    var timestamp: String?
}

struct MessageLocalMeta: Codable, Equatable {
    var deleted: Bool?
    var deletedStyle: String?
    var editHistory: [PastEditRecord]?
    var editsInline: Bool?
    var pending: Bool?
    var failed: Bool?

    enum CodingKeys: String, CodingKey {
        case deleted, pending, failed
        case deletedStyle = "deleted_style"
        case editHistory = "edit_history"
        case editsInline = "edits_inline"
    }
}

struct MessageReferenceLite: Codable, Equatable {
    var type: Int?
    var messageId: String?
    var channelId: String?
    var guildId: String?

    enum CodingKeys: String, CodingKey {
        case type
        case messageId = "message_id"
        case channelId = "channel_id"
        case guildId = "guild_id"
    }
}

struct MessageMemberLite: Codable, Equatable {
    var nick: String?
    var roles: [String]?
}

final class BoxedMessage: Codable, Equatable {
    let value: DiscordMessage
    init(_ value: DiscordMessage) { self.value = value }
    static func == (lhs: BoxedMessage, rhs: BoxedMessage) -> Bool { lhs.value == rhs.value }
    init(from decoder: Decoder) throws { self.value = try DiscordMessage(from: decoder) }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

struct StickerItemLite: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var formatType: Int?

    enum CodingKeys: String, CodingKey {
        case id, name
        case formatType = "format_type"
    }
}

struct DiscordMessage: Codable, Identifiable, Equatable {
    var id: String
    var channelId: String
    var guildId: String?
    var author: DiscordUser
    var member: MessageMemberLite?
    var content: String
    var timestamp: String
    var editedTimestamp: String?
    var attachments: [MessageAttachment]?
    var embeds: [MessageEmbed]?
    var referencedMessage: BoxedMessage?
    var messageReference: MessageReferenceLite?
    var stickerItems: [StickerItemLite]?
    var reactions: [MessageReaction]?
    var pinned: Bool?
    var type: Int?
    var meta: MessageLocalMeta?

    enum CodingKeys: String, CodingKey {
        case id, author, member, content, timestamp, attachments, embeds, reactions, pinned, type, meta
        case channelId = "channel_id"
        case guildId = "guild_id"
        case editedTimestamp = "edited_timestamp"
        case referencedMessage = "referenced_message"
        case messageReference = "message_reference"
        case stickerItems = "sticker_items"
    }

    var displayName: String {
        if let nick = member?.nick, !nick.isEmpty { return nick }
        return author.displayName
    }

    var isDeletedByLogger: Bool { meta?.deleted == true }
    var isEdited: Bool { editedTimestamp != nil && !(editedTimestamp?.isEmpty ?? true) }
    var isPinned: Bool { pinned == true }
}

struct RelationshipLite: Codable, Identifiable, Equatable {
    var id: String
    var type: Int // 1 friend, 2 blocked, 3 incoming, 4 outgoing
    var user: DiscordUser?
}

struct PresenceLite: Codable, Equatable {
    var userId: String
    var status: String
    var customText: String?
}

struct ProfileMetaData: Codable, Equatable {
    var bio: String?
    var pronouns: String?
    var banner: String?
    var accentColor: UInt32?

    enum CodingKeys: String, CodingKey {
        case bio, pronouns, banner
        case accentColor = "accent_color"
    }
}

struct MutualGuildLite: Codable, Identifiable, Equatable {
    var id: String
    var nick: String?
}

struct ProfileBadge: Codable, Equatable {
    var description: String
    var icon: String
}

struct UserProfileData: Codable, Equatable {
    var badges: [ProfileBadge]?
    var guildBadges: [ProfileBadge]?
    var guildProfile: ProfileMetaData?
    var user: DiscordUser
    var userProfile: ProfileMetaData?
    var guildMember: MessageMemberLite?
    var mutualGuilds: [MutualGuildLite]?

    enum CodingKeys: String, CodingKey {
        case user
        case badges
        case guildBadges = "guild_badges"
        case guildProfile = "guild_member_profile"
        case userProfile = "user_profile"
        case guildMember = "guild_member"
        case mutualGuilds = "mutual_guilds"
    }
}

// MARK: - Plugins Models

enum PluginSettingValue: Codable, Equatable {
    case bool(Bool)
    case number(Double)
    case text(String)

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let n = try? c.decode(Double.self) { self = .number(n); return }
        if let s = try? c.decode(String.self) { self = .text(s); return }
        self = .text("")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .text(let s): try c.encode(s)
        }
    }

    var boolValue: Bool {
        if case .bool(let b) = self { return b }
        return false
    }

    var numberValue: Double {
        if case .number(let n) = self { return n }
        if case .text(let s) = self { return Double(s) ?? 0 }
        return 0
    }

    var textValue: String {
        switch self {
        case .text(let s): return s
        case .number(let n): return String(n)
        case .bool(let b): return b ? "true" : "false"
        }
    }
}

struct PluginSelectOption: Codable, Identifiable, Equatable {
    var value: String
    var label: String
    var id: String { value }
}

struct PluginSettingDef: Codable, Identifiable, Equatable {
    var key: String
    var label: String
    var description: String
    var kind: String // "bool", "text", "number", "select"
    var value: PluginSettingValue
    var multiline: Bool?
    var placeholder: String?
    var min: Double?
    var max: Double?
    var options: [PluginSelectOption]?

    var id: String { key }
}

struct PluginInfo: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var description: String
    var authors: [String]
    var vencordEquivalent: String?
    var defaultEnabled: Bool
    var enabled: Bool
    var crashed: String?
    var settings: [PluginSettingDef]

    enum CodingKeys: String, CodingKey {
        case id, name, description, authors, enabled, crashed, settings
        case vencordEquivalent = "vencord_equivalent"
        case defaultEnabled = "default_enabled"
    }
}

struct PluginMessageAction: Codable, Identifiable, Equatable {
    var pluginId: String
    var actionId: String
    var label: String
    var danger: Bool
    var icon: String?

    var id: String { "\(pluginId):\(actionId)" }

    enum CodingKeys: String, CodingKey {
        case label, danger, icon
        case pluginId = "plugin_id"
        case actionId = "action_id"
    }
}

// MARK: - Theme Models

struct ThemeConfigDTO: Codable, Equatable {
    var source: String?
    var quickCss: String
    var base: String

    enum CodingKeys: String, CodingKey {
        case source, base
        case quickCss = "quick_css"
    }
}

struct ThemeMetaDTO: Codable, Equatable {
    var name: String?
    var author: String?
    var description: String?
    var version: String?
}

struct ThemeMappedItem: Codable, Identifiable, Equatable {
    var slot: String
    var label: String
    var variable: String
    var color: [Int]
    var id: String { "\(slot)-\(variable)" }
}

struct FailedImportDTO: Codable, Equatable {
    var url: String
    var reason: String
}

struct ThemeTranslationResult: Codable, Equatable {
    var palette: [String: [Int]]
    var mapped: [ThemeMappedItem]
    var variablesFound: Int
    var warnings: [String]
    var wallpaper: String?
    var seeThrough: Bool
    var meta: ThemeMetaDTO
    var failedImport: FailedImportDTO?
    var config: ThemeConfigDTO

    enum CodingKeys: String, CodingKey {
        case palette, mapped, warnings, wallpaper, meta, config
        case variablesFound = "variables_found"
        case seeThrough = "see_through"
        case failedImport = "failed_import"
    }
}

struct LocalThemeItem: Codable, Identifiable, Equatable {
    var filename: String
    var name: String
    var meta: ThemeMetaDTO
    var id: String { filename }
}
