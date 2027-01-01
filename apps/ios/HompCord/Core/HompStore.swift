import Foundation
import SwiftUI

enum SessionMode: Equatable {
    case signedOut
    case demo
    case live
}

enum ConnectionState: Equatable {
    case offline
    case connecting
    case connected
    case disconnected(String)
}

@MainActor
final class HompStore: ObservableObject {
    @Published var call = CallState()
    @Published var incoming: DiscordChannel?
    @Published var pendingCall: DiscordChannel?
    @Published var liveStreams: [String: String] = [:]
    var ongoingDMs = Set<String>()
    var permissionRequest: UUID?
    let capture = AppCapture()

    @Published var mode: SessionMode = .signedOut
    @Published var connection: ConnectionState = .offline
    @Published var currentUser: DiscordUser?
    @Published var myStatus: String = "online"
    @Published var myCustomText: String = ""

    @Published var guilds: [DiscordGuild] = []
    @Published var privateChannels: [DiscordChannel] = []
    @Published var usersById: [String: DiscordUser] = [:]
    @Published var relationships: [RelationshipLite] = []
    @Published var presences: [String: PresenceLite] = [:]
    @Published var messagesByChannel: [String: [DiscordMessage]] = [:]
    @Published var loadingChannels: Set<String> = []
    @Published var typingUsers: [String: Set<String>] = [:]

    @Published var selectedGuildId: String? // nil == DMs
    @Published var selectedChannelId: String?

    @Published var plugins: [PluginInfo] = []
    @Published var pinnedPluginIds: Set<String> = []

    @Published var palette: HompPalette = .basePalette("dark")
    @Published var themeConfig: ThemeConfigDTO = ThemeConfigDTO(source: nil, quickCss: "", base: "dark")
    @Published var themeResult: ThemeTranslationResult?
    @Published var localThemes: [LocalThemeItem] = []

    @Published var showLoginSheet = false
    @Published var activeProfileRequest: ProfileSheetRequest?
    @Published var activeEmbedURL: URL?
    @Published var activeImageURL: URL?
    @Published var toastError: String?
    @Published var toastInfo: String?

    @Published var appLockEnabled: Bool = false
    @Published var isAppLocked: Bool = false

    @Published private(set) var receivedReady = false
    private var sessionGeneration = 0
    private var drafts: [String: ChatDraft] = [:]

    func draft(for channel: String) -> ChatDraft {
        if let saved = drafts[channel] { return saved }
        let draft = ChatDraft()
        drafts[channel] = draft
        return draft
    }

    private let bridge = HompCoreBridge.shared
    private var eventLoopTask: Task<Void, Never>?
    private var initialized = false

    private let pinnedKey = "hompcord.pinnedPlugins"
    private let appLockKey = "hompcord.appLockEnabled"

    struct ProfileSheetRequest: Identifiable {
        let id = UUID()
        let userId: String
        let guildId: String?
    }

    init() {
        if let savedPins = UserDefaults.standard.array(forKey: pinnedKey) as? [String] {
            pinnedPluginIds = Set(savedPins)
        }
        appLockEnabled = UserDefaults.standard.bool(forKey: appLockKey)
        if appLockEnabled {
            isAppLocked = true
        }
        bootstrap()
    }

    func bootstrap() {
        guard !initialized else { return }
        initialized = true
        let languages = Locale.preferredLanguages.isEmpty ? ["en-US", "en"] : Array(Locale.preferredLanguages.prefix(8))
        let tz = TimeZone.current.identifier
        do {
            _ = try bridge.initialize(
                dataDir: ProtectedStorage.dataDirectory.path,
                cacheDir: ProtectedStorage.cacheDirectory.path,
                languages: languages,
                timezone: tz
            )
            reloadPlugins()
            reloadThemeState()
        } catch {
            toastError = "Помилка ініціалізації ядра: \(error.localizedDescription)"
        }

        startEventLoop()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--demo") {
            startDemo()
            return
        }
        #endif

        if let savedToken = KeychainStore.loadToken(), !savedToken.isEmpty {
            startLive(token: savedToken, saveToKeychain: false)
        }
    }

    private func startEventLoop() {
        eventLoopTask?.cancel()
        eventLoopTask = Task.detached(priority: .userInitiated) { [weak self] in
            while !Task.isCancelled {
                if let event = HompCoreBridge.shared.pollEvent(timeoutMs: 250) {
                    await self?.handleCoreEvent(event)
                }
            }
        }
    }

    func startDemo() {
        resetSessionData()
        mode = .demo
        connection = .connecting
        do {
            try bridge.startDemo()
            reloadPlugins()
        } catch {
            connection = .offline
            mode = .signedOut
            toastError = error.localizedDescription
        }
    }

    func startLive(token: String, saveToKeychain: Bool) {
        if saveToKeychain {
            KeychainStore.saveToken(token)
        }
        resetSessionData()
        mode = .live
        connection = .connecting
        do {
            try bridge.startSession(token: token, status: myStatus)
            Task {
                _ = await bridge.fetchBuildNumber()
            }
        } catch {
            connection = .offline
            mode = .signedOut
            toastError = error.localizedDescription
        }
    }

    func completeWebLogin(token: String) {
        showLoginSheet = false
        startLive(token: token, saveToKeychain: true)
    }

    func signOut() async {
        await bridge.logout()
        KeychainStore.deleteToken()
        ProtectedStorage.clearCache()
        resetSessionData()
        mode = .signedOut
        connection = .offline
    }

    private func resetSessionData() {
        resetCalls()
        sessionGeneration &+= 1
        receivedReady = false
        drafts.removeAll()
        currentUser = nil
        guilds = []
        privateChannels = []
        usersById = [:]
        relationships = []
        presences = [:]
        messagesByChannel = [:]
        loadingChannels = []
        typingUsers = [:]
        selectedGuildId = nil
        selectedChannelId = nil
    }

    // MARK: - Gateway Event Handling

    private func handleCoreEvent(_ event: [String: Any]) {
        let type = event["type"] as? String ?? ""
        switch type {
        case "media":
            handleMedia(event)
        case "connecting":
            resetCalls()
            connection = .connecting
        case "connected":
            connection = .connected
        case "disconnected":
            resetCalls()
            let reason = event["reason"] as? String ?? "З'єднання втрачено"
            connection = .disconnected(reason)
        case "token_refreshed":
            if let newTok = event["token"] as? String, !newTok.isEmpty {
                KeychainStore.saveToken(newTok)
            }
        case "auth_failed":
            let reason = event["reason"] as? String ?? "Сесія закінчилася"
            KeychainStore.deleteToken()
            bridge.stopSession()
            resetSessionData()
            mode = .signedOut
            connection = .offline
            toastError = reason
        case "fatal":
            let reason = event["reason"] as? String ?? "Критична помилка gateway"
            connection = .disconnected(reason)
            toastError = reason
        case "dispatch":
            guard let name = event["name"] as? String else { return }
            handleDispatch(name: name, data: event["data"])
        default:
            break
        }
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from object: Any?) -> T? {
        guard let object, !(object is NSNull),
              JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else {
            return nil
        }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func handleDispatch(name: String, data: Any?) {
        if let event = data as? [String: Any] { observeCalls(name, event) }
        switch name {
        case "READY":
            guard let dict = data as? [String: Any] else { return }
            if let user = decodeJSON(DiscordUser.self, from: dict["user"]) {
                currentUser = user
                usersById[user.id] = user
            }
            receivedReady = currentUser != nil
            if let raw = dict["users"] as? [[String: Any]] {
                let users = decodeJSON([DiscordUser].self, from: raw) ?? raw.compactMap { decodeJSON(DiscordUser.self, from: $0) }
                for u in users { usersById[u.id] = u }
            }
            if let rels = decodeJSON([RelationshipLite].self, from: dict["relationships"]) {
                relationships = rels
                for r in rels {
                    if let u = r.user { usersById[u.id] = u }
                }
            }
            if let rawPresences = dict["presences"] as? [[String: Any]] {
                for p in rawPresences { parsePresence(p) }
            }
            if let rawSessions = dict["sessions"] as? [[String: Any]], let first = rawSessions.first {
                if let st = first["status"] as? String { myStatus = st }
                if let acts = first["activities"] as? [[String: Any]],
                   let custom = acts.first(where: { ($0["type"] as? Int) == 4 }),
                   let state = custom["state"] as? String {
                    myCustomText = state
                }
            }
            if let raw = dict["private_channels"] as? [[String: Any]] {
                let dms = decodeJSON([DiscordChannel].self, from: raw) ?? raw.compactMap { decodeJSON(DiscordChannel.self, from: $0) }
                privateChannels = dms
                for dm in dms {
                    for u in dm.recipients ?? [] { usersById[u.id] = u }
                }
            }
            if let rawGuilds = dict["guilds"] as? [[String: Any]] {
                guilds = rawGuilds.compactMap(parseGuild)
                if !guilds.contains(where: { $0.id == selectedGuildId }), let first = guilds.first {
                    selectedGuildId = first.id
                }
            }

        case "GUILD_CREATE":
            if let dict = data as? [String: Any], let guild = parseGuild(dict) {
                if let idx = guilds.firstIndex(where: { $0.id == guild.id }) {
                    guilds[idx] = guild
                } else {
                    guilds.append(guild)
                }
            }

        case "GUILD_DELETE":
            if let dict = data as? [String: Any], let gid = dict["id"] as? String {
                guilds.removeAll { $0.id == gid }
                if selectedGuildId == gid { selectedGuildId = guilds.first?.id }
            }

        case "CHANNEL_CREATE":
            if let ch = decodeJSON(DiscordChannel.self, from: data) {
                if ch.isDM {
                    if !privateChannels.contains(where: { $0.id == ch.id }) {
                        privateChannels.insert(ch, at: 0)
                    }
                } else if let gid = ch.guildId, let idx = guilds.firstIndex(where: { $0.id == gid }) {
                    var list = guilds[idx].channels ?? []
                    if !list.contains(where: { $0.id == ch.id }) {
                        list.append(ch)
                        guilds[idx].channels = list
                    }
                }
            }

        case "MESSAGE_CREATE":
            if let msg = decodeJSON(DiscordMessage.self, from: data) {
                usersById[msg.author.id] = msg.author
                upsertMessage(msg)
                typingUsers[msg.channelId]?.remove(msg.author.id)
            }

        case "MESSAGE_UPDATE":
            if let msg = decodeJSON(DiscordMessage.self, from: data) {
                upsertMessage(msg)
            } else if let dict = data as? [String: Any],
                      let chId = dict["channel_id"] as? String,
                      let msgId = dict["id"] as? String,
                      var list = messagesByChannel[chId],
                      let idx = list.firstIndex(where: { $0.id == msgId }) {
                if let content = dict["content"] as? String { list[idx].content = content }
                if let edited = dict["edited_timestamp"] as? String { list[idx].editedTimestamp = edited }
                if let pinned = dict["pinned"] as? Bool { list[idx].pinned = pinned }
                messagesByChannel[chId] = list
            }

        case "MESSAGE_DELETE":
            if let dict = data as? [String: Any],
               let chId = dict["channel_id"] as? String,
               let msgId = dict["id"] as? String {
                messagesByChannel[chId]?.removeAll { $0.id == msgId }
            }

        case "MESSAGE_REACTION_ADD", "MESSAGE_REACTION_REMOVE":
            guard let dict = data as? [String: Any],
                  let chId = dict["channel_id"] as? String,
                  let msgId = dict["message_id"] as? String,
                  let uid = dict["user_id"] as? String,
                  let emoji = decodeJSON(ReactionEmoji.self, from: dict["emoji"]),
                  var list = messagesByChannel[chId],
                  let idx = list.firstIndex(where: { $0.id == msgId }) else { return }
            let isAdd = name == "MESSAGE_REACTION_ADD"
            let isMe = uid == currentUser?.id
            var reactions = list[idx].reactions ?? []
            if let rIdx = reactions.firstIndex(where: { $0.emoji.matches(emoji) }) {
                reactions[rIdx].count = isAdd ? reactions[rIdx].count + 1 : max(0, reactions[rIdx].count - 1)
                if isMe { reactions[rIdx].me = isAdd }
                if reactions[rIdx].count == 0 { reactions.remove(at: rIdx) }
            } else if isAdd {
                reactions.append(MessageReaction(count: 1, me: isMe, emoji: emoji))
            }
            list[idx].reactions = reactions
            messagesByChannel[chId] = list

        case "PRESENCE_UPDATE":
            if let dict = data as? [String: Any] {
                parsePresence(dict)
            }

        case "TYPING_START":
            if let dict = data as? [String: Any],
               let chId = dict["channel_id"] as? String,
               let uid = dict["user_id"] as? String,
               uid != currentUser?.id {
                var set = typingUsers[chId] ?? []
                set.insert(uid)
                typingUsers[chId] = set
                Task {
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    _ = await MainActor.run {
                        self.typingUsers[chId]?.remove(uid)
                    }
                }
            }

        case "SESSIONS_REPLACE":
            if let arr = data as? [[String: Any]], let first = arr.first {
                if let st = first["status"] as? String { myStatus = st }
            }

        default:
            break
        }
    }

    private func parseGuild(_ dict: [String: Any]) -> DiscordGuild? {
        var mutable = dict
        // READY keeps channels/roles/emojis as JSON strings to save RAM — decode them for Swift!
        for key in ["channels", "roles", "emojis", "stickers"] {
            if let text = mutable[key] as? String,
               let rawData = text.data(using: .utf8),
               let parsed = try? JSONSerialization.jsonObject(with: rawData) {
                mutable[key] = parsed
            }
        }
        if let list = mutable["channels"] as? [[String: Any]] {
            // A single unexpected channel should not discard the whole server.
            if decodeJSON([DiscordChannel].self, from: list) == nil {
                mutable["channels"] = list.filter { decodeJSON(DiscordChannel.self, from: $0) != nil }
            }
        }
        if let props = mutable["properties"] as? [String: Any] {
            for (k, v) in props where mutable[k] == nil {
                mutable[k] = v
            }
        }
        guard let guild = decodeJSON(DiscordGuild.self, from: mutable) else { return nil }
        for m in guild.members ?? [] {
            if let u = m.user { usersById[u.id] = u }
        }
        return guild
    }

    private func parsePresence(_ dict: [String: Any]) {
        guard let userObj = dict["user"] as? [String: Any],
              let uid = userObj["id"] as? String,
              let status = dict["status"] as? String else { return }
        var custom: String?
        if let acts = dict["activities"] as? [[String: Any]] {
            if let c = acts.first(where: { ($0["type"] as? Int) == 4 }),
               let s = c["state"] as? String, !s.isEmpty {
                custom = s
            } else if let playing = acts.first(where: { let n = $0["name"] as? String ?? ""; return !n.isEmpty && n != "Custom Status" }) {
                custom = playing["name"] as? String
            }
        }
        presences[uid] = PresenceLite(userId: uid, status: status, customText: custom)
    }

    private func upsertMessage(_ msg: DiscordMessage) {
        var list = messagesByChannel[msg.channelId] ?? []
        if let idx = list.firstIndex(where: { $0.id == msg.id }) {
            list[idx] = msg
        } else {
            list.append(msg)
            list.sort { (UInt64($0.id) ?? 0) < (UInt64($1.id) ?? 0) }
        }
        messagesByChannel[msg.channelId] = list
    }

    // MARK: - Actions

    func loadChannel(_ channel: DiscordChannel) {
        selectedChannelId = channel.id
        if let gid = channel.guildId {
            bridge.subscribeGuild(guildId: gid, channelId: channel.id)
        }
        Task {
            await fetchMessages(channelId: channel.id, beforeId: nil)
        }
    }

    func fetchMessages(channelId: String, beforeId: String?) async {
        let generation = sessionGeneration
        guard loadingChannels.insert(channelId).inserted else { return }
        defer { if generation == sessionGeneration { loadingChannels.remove(channelId) } }
        do {
            let fetched = try await bridge.fetchMessages(channelId: channelId, beforeId: beforeId, limit: 50)
            guard generation == sessionGeneration else { return }
            let chronological = fetched.reversed()
            // A gateway event can arrive while the HTTP request is in flight.
            let latestFetched = fetched.compactMap { UInt64($0.id) }.max() ?? 0
            var existing = (messagesByChannel[channelId] ?? []).filter {
                beforeId != nil || (UInt64($0.id) ?? 0) > latestFetched
            }
            for m in chronological {
                usersById[m.author.id] = m.author
                if !existing.contains(where: { $0.id == m.id }) {
                    existing.append(m)
                }
            }
            existing.sort { (UInt64($0.id) ?? 0) < (UInt64($1.id) ?? 0) }
            messagesByChannel[channelId] = existing
            if beforeId == nil, selectedChannelId == channelId, let last = existing.last {
                bridge.ackMessage(channelId: channelId, messageId: last.id)
            }
        } catch {
            guard generation == sessionGeneration else { return }
            toastError = "Не вдалося завантажити повідомлення: \(error.localizedDescription)"
        }
    }

    func sendMessage(
        channelId: String,
        content: String,
        replyTo: DiscordMessage?,
        replyMention: Bool,
        attachments: [HompCoreBridge.AttachmentUpload]
    ) async -> Bool {
        let generation = sessionGeneration
        do {
            guard let sent = try await bridge.sendMessage(
                channelId: channelId,
                content: content,
                replyToMessageId: replyTo?.id,
                replyToGuildId: replyTo?.guildId,
                replyMention: replyMention,
                attachments: attachments
            ) else { return false }
            guard generation == sessionGeneration else { return false }
            upsertMessage(sent)
            return true
        } catch {
            guard generation == sessionGeneration else { return false }
            toastError = "Не вдалося надіслати: \(error.localizedDescription)"
            return false
        }
    }

    func editMessage(_ msg: DiscordMessage, newContent: String) async -> Bool {
        let generation = sessionGeneration
        do {
            guard let updated = try await bridge.editMessage(channelId: msg.channelId, messageId: msg.id, content: newContent),
                  generation == sessionGeneration else { return false }
            upsertMessage(updated)
            return true
        } catch {
            guard generation == sessionGeneration else { return false }
            toastError = "Не вдалося змінити: \(error.localizedDescription)"
            return false
        }
    }

    func deleteMessage(_ msg: DiscordMessage) async {
        do {
            try await bridge.deleteMessage(channelId: msg.channelId, messageId: msg.id)
        } catch {
            toastError = "Не вдалося видалити: \(error.localizedDescription)"
        }
    }

    func toggleReaction(on msg: DiscordMessage, emoji: ReactionEmoji) async {
        let alreadyMe = (msg.reactions ?? []).first(where: { $0.emoji.matches(emoji) })?.me ?? false
        do {
            try await bridge.toggleReaction(channelId: msg.channelId, messageId: msg.id, emoji: emoji, add: !alreadyMe)
        } catch {
            toastError = error.localizedDescription
        }
    }

    func setPinned(_ msg: DiscordMessage, pinned: Bool) async {
        do {
            try await bridge.setPinned(channelId: msg.channelId, messageId: msg.id, pinned: pinned)
        } catch {
            toastError = error.localizedDescription
        }
    }

    func openDM(with userId: String) async -> DiscordChannel? {
        do {
            let dm = try await bridge.openDM(userId: userId)
            if !privateChannels.contains(where: { $0.id == dm.id }) {
                privateChannels.insert(dm, at: 0)
            }
            selectedGuildId = nil
            return dm
        } catch {
            toastError = error.localizedDescription
            return nil
        }
    }

    func updatePresence(status: String, customText: String) {
        myStatus = status
        myCustomText = customText
        bridge.updatePresence(status: status, customText: customText.isEmpty ? nil : customText, customEmoji: nil)
    }

    // MARK: - Helpers

    func isPluginEnabled(_ id: String) -> Bool {
        plugins.first(where: { $0.id == id })?.enabled ?? false
    }

    func isUserBlocked(_ userId: String) -> Bool {
        relationships.contains { $0.id == userId && $0.type == 2 }
    }

    func roleColor(for msg: DiscordMessage) -> Color? {
        guard let gid = msg.guildId,
              let guild = guilds.first(where: { $0.id == gid }),
              let memberRoles = msg.member?.roles,
              !memberRoles.isEmpty,
              let roles = guild.roles else { return nil }
        let matched = roles
            .filter { memberRoles.contains($0.id) && ($0.color ?? 0) != 0 }
            .sorted { ($0.position ?? 0) > ($1.position ?? 0) }
        guard let hex = matched.first?.color else { return nil }
        return Color(hexRGB: hex)
    }

    func userNamesMap() -> [String: String] {
        var map: [String: String] = [:]
        for (k, u) in usersById { map[k] = u.displayName }
        return map
    }

    func triggerTyping(channelId: String) {
        bridge.triggerTyping(channelId: channelId)
    }

    func shouldReplyMention(channelId: String, authorId: String) -> Bool {
        bridge.shouldReplyMention(channelId: channelId, authorId: authorId)
    }

    func pluginActions(for msg: DiscordMessage) -> [PluginMessageAction] {
        bridge.messageActions(for: msg)
    }

    func runPluginAction(_ action: PluginMessageAction, on msg: DiscordMessage) {
        do {
            let res = try bridge.runMessageAction(pluginId: action.pluginId, actionId: action.actionId, message: msg)
            if let updated = res.message {
                upsertMessage(updated)
            }
            if res.kind == "remove_message" {
                messagesByChannel[msg.channelId]?.removeAll { $0.id == msg.id }
            } else if res.kind == "open_url", let raw = res.url, let url = URL(string: raw), url.scheme == "https" {
                UIApplication.shared.open(url)
            } else if res.kind == "translate" {
                toastInfo = "Офлайн-перекладач (fxtranslate) запланований на етап 2."
            }
        } catch {
            toastError = error.localizedDescription
        }
    }

    // MARK: - Plugins

    func reloadPlugins() {
        if let list = try? bridge.listPlugins() {
            plugins = list
        }
    }

    func setPluginEnabled(_ id: String, enabled: Bool) {
        do {
            plugins = try bridge.setPluginEnabled(id: id, enabled: enabled)
        } catch {
            toastError = error.localizedDescription
        }
    }

    func setPluginSetting(pluginId: String, key: String, value: PluginSettingValue) {
        do {
            plugins = try bridge.setPluginSetting(id: pluginId, key: key, value: value)
        } catch {
            toastError = error.localizedDescription
        }
    }

    func togglePinPlugin(_ id: String) {
        if pinnedPluginIds.contains(id) {
            pinnedPluginIds.remove(id)
        } else {
            pinnedPluginIds.insert(id)
        }
        UserDefaults.standard.set(Array(pinnedPluginIds), forKey: pinnedKey)
    }

    // MARK: - Themes

    func reloadThemeState() {
        if let cfg = try? bridge.themeConfig() {
            themeConfig = cfg
            palette = .basePalette(cfg.base)
        }
        localThemes = (try? bridge.listLocalThemes()) ?? []
        if themeConfig.source != nil || !themeConfig.quickCss.isEmpty {
            Task {
                await applyThemeSource(themeConfig.source, base: themeConfig.base)
            }
        }
    }

    func applyThemeSource(_ source: String?, base: String) async {
        do {
            let res = try await bridge.applyThemeSource(source, base: base)
            themeResult = res
            themeConfig = res.config
            palette = .applying(res)
            if let fail = res.failedImport {
                toastInfo = "Не вдалося завантажити @import: \(fail.reason)"
            }
        } catch {
            toastError = "Помилка теми: \(error.localizedDescription)"
        }
    }

    func applyQuickCSS(_ quickCSS: String, base: String) {
        do {
            let res = try bridge.applyThemeCSS("", base: base, quickCSS: quickCSS, source: themeConfig.source)
            themeResult = res
            themeConfig = res.config
            palette = .applying(res)
            toastInfo = "QuickCSS застосовано (\(res.variablesFound) змінних)."
        } catch {
            toastError = "Помилка QuickCSS: \(error.localizedDescription)"
        }
    }

    func importLocalTheme(filename: String, css: String) async {
        do {
            try bridge.saveLocalTheme(filename: filename, css: css)
            localThemes = (try? bridge.listLocalThemes()) ?? []
            await applyThemeSource("local:\(filename)", base: themeConfig.base)
            toastInfo = "Тему \(filename) імпортовано."
        } catch {
            toastError = error.localizedDescription
        }
    }

    func deleteLocalTheme(filename: String) {
        do {
            try bridge.deleteLocalTheme(filename: filename)
            localThemes = (try? bridge.listLocalThemes()) ?? []
            if themeConfig.source == "local:\(filename)" {
                Task { await applyThemeSource(nil, base: themeConfig.base) }
            }
        } catch {
            toastError = error.localizedDescription
        }
    }

    func setAppLockEnabled(_ enabled: Bool) {
        appLockEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: appLockKey)
        if !enabled { isAppLocked = false }
    }
}
