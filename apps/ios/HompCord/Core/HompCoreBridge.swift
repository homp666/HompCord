import Foundation

enum HompCoreError: LocalizedError {
    case bridge(String)
    case invalidJSON

    var errorDescription: String? {
        switch self {
        case .bridge(let message): return message
        case .invalidJSON: return "Некоректна відповідь від Rust-ядра."
        }
    }
}

/// Safe Swift wrapper around the C-ABI functions exported by `crates/homp_ffi`.
final class HompCoreBridge: @unchecked Sendable {
    static let shared = HompCoreBridge()

    private init() {}

    func call(_ request: [String: Any]) throws {
        _ = try decodeResult(homp_call(jsonString(request)))
    }

    private func takeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr else { return nil }
        defer { homp_string_free(ptr) }
        return String(cString: ptr)
    }

    private func parseJSONObject(_ ptr: UnsafeMutablePointer<CChar>?) throws -> [String: Any] {
        guard let raw = takeString(ptr),
              let data = raw.data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HompCoreError.invalidJSON
        }
        return obj
    }

    private func decodeResult(_ ptr: UnsafeMutablePointer<CChar>?) throws -> [String: Any] {
        let obj = try parseJSONObject(ptr)
        if let ok = obj["ok"] as? Bool, !ok {
            let err = obj["error"] as? String ?? "Невідома помилка"
            throw HompCoreError.bridge(err)
        }
        return obj
    }

    private func jsonString(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    private func decode<T: Decodable>(_ type: T.Type, from object: Any?) throws -> T {
        guard let object else { throw HompCoreError.invalidJSON }
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func initialize(dataDir: String, cacheDir: String, languages: [String], timezone: String) throws -> [String: Any] {
        let langsJSON = jsonString(languages)
        return try decodeResult(homp_init(dataDir, cacheDir, langsJSON, timezone))
    }

    func setIdentity(languages: [String], timezone: String) throws {
        let langsJSON = jsonString(languages)
        _ = try decodeResult(homp_set_identity(langsJSON, timezone))
    }

    func fetchBuildNumber() async -> UInt64? {
        await Task.detached(priority: .utility) {
            guard let obj = try? self.decodeResult(homp_fetch_client_build_number()),
                  let num = obj["build_number"] as? NSNumber else {
                return nil
            }
            return num.uint64Value
        }.value
    }

    func tokenTag(_ token: String) -> String {
        guard let obj = try? decodeResult(homp_token_tag(token)),
              let tag = obj["tag"] as? String else {
            return "unknown"
        }
        return tag
    }

    func loginHandoffJS(capability: String, answerFn: String, maxRequest: UInt32 = 262_144) throws -> String {
        let obj = try decodeResult(homp_login_handoff_js(capability, answerFn, maxRequest))
        guard let js = obj["js"] as? String else { throw HompCoreError.invalidJSON }
        return js
    }

    enum LoginPageOutcome {
        case held(token: String, locale: String?, requiredActions: [String])
        case answer([String: Any])
        case error(String)
    }

    func loginPageRequest(_ request: [String: Any]) async -> LoginPageOutcome {
        let reqJSON = jsonString(request)
        return await Task.detached(priority: .userInitiated) {
            guard let obj = try? self.parseJSONObject(homp_login_page_request(reqJSON)),
                  let status = obj["status"] as? String else {
                return .error("Invalid FFI response")
            }
            switch status {
            case "held":
                guard let token = obj["token"] as? String else {
                    return .error("Missing token in held response")
                }
                let locale = obj["locale"] as? String
                let actions = obj["required_actions"] as? [String] ?? []
                return .held(token: token, locale: locale, requiredActions: actions)
            case "answer":
                if let ans = obj["answer"] as? [String: Any] {
                    return .answer(ans)
                }
                return .error("Missing answer object")
            default:
                return .error(obj["error"] as? String ?? "Request failed")
            }
        }.value
    }

    func startDemo() throws {
        _ = try decodeResult(homp_start_demo())
    }

    func startSession(token: String, status: String) throws {
        _ = try decodeResult(homp_start_session(token, status))
    }

    func stopSession() {
        _ = try? decodeResult(homp_stop_session())
    }

    func logout() async {
        await Task.detached(priority: .userInitiated) {
            _ = try? self.decodeResult(homp_logout())
        }.value
    }

    func pollEvent(timeoutMs: UInt32 = 250) -> [String: Any]? {
        guard let raw = takeString(homp_poll_event(timeoutMs)),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj
    }

    func updatePresence(status: String, customText: String?, customEmoji: String?) {
        _ = try? decodeResult(homp_send_gateway_presence(status, customText, customEmoji))
    }

    func subscribeGuild(guildId: String, channelId: String) {
        _ = try? decodeResult(homp_subscribe_guild(guildId, channelId))
    }

    func fetchMessages(channelId: String, beforeId: String? = nil, limit: UInt8 = 50) async throws -> [DiscordMessage] {
        try await Task.detached(priority: .userInitiated) {
            let obj = try self.decodeResult(homp_fetch_messages(channelId, beforeId, limit))
            return try self.decode([DiscordMessage].self, from: obj["messages"])
        }.value
    }

    struct AttachmentUpload {
        let path: String
        let filename: String
        let description: String?
    }

    func sendMessage(
        channelId: String,
        content: String,
        replyToMessageId: String? = nil,
        replyToGuildId: String? = nil,
        replyMention: Bool = true,
        attachments: [AttachmentUpload] = []
    ) async throws -> DiscordMessage? {
        var payload: [String: Any] = [
            "channel_id": channelId,
            "content": content,
            "reply_mention": replyMention,
            "attachment_paths": attachments.map { item -> [String: Any] in
                var d: [String: Any] = ["path": item.path, "filename": item.filename]
                if let desc = item.description, !desc.isEmpty { d["description"] = desc }
                return d
            }
        ]
        if let reply = replyToMessageId { payload["reply_to_message_id"] = reply }
        if let guild = replyToGuildId { payload["reply_to_guild_id"] = guild }
        let json = jsonString(payload)
        return try await Task.detached(priority: .userInitiated) {
            let obj = try self.decodeResult(homp_send_message(json))
            if (obj["cancelled"] as? Bool) == true { return nil }
            return try self.decode(DiscordMessage.self, from: obj["message"])
        }.value
    }

    func editMessage(channelId: String, messageId: String, content: String) async throws -> DiscordMessage? {
        try await Task.detached(priority: .userInitiated) {
            let obj = try self.decodeResult(homp_edit_message(channelId, messageId, content))
            if (obj["cancelled"] as? Bool) == true { return nil }
            return try self.decode(DiscordMessage.self, from: obj["message"])
        }.value
    }

    func deleteMessage(channelId: String, messageId: String) async throws {
        try await Task.detached(priority: .userInitiated) {
            _ = try self.decodeResult(homp_delete_message(channelId, messageId))
        }.value
    }

    func toggleReaction(channelId: String, messageId: String, emoji: ReactionEmoji, add: Bool) async throws {
        let data = try JSONEncoder().encode(emoji)
        let str = String(data: data, encoding: .utf8) ?? "{}"
        try await Task.detached(priority: .userInitiated) {
            _ = try self.decodeResult(homp_toggle_reaction(channelId, messageId, str, add))
        }.value
    }

    func triggerTyping(channelId: String) {
        Task.detached(priority: .utility) {
            _ = try? self.decodeResult(homp_trigger_typing(channelId))
        }
    }

    func shouldReplyMention(channelId: String, authorId: String) -> Bool {
        homp_should_reply_mention(channelId, authorId)
    }

    func fetchUserProfile(userId: String, guildId: String?) async throws -> UserProfileData {
        try await Task.detached(priority: .userInitiated) {
            let obj = try self.decodeResult(homp_fetch_user_profile(userId, guildId))
            return try self.decode(UserProfileData.self, from: obj["profile"])
        }.value
    }

    func openDM(userId: String) async throws -> DiscordChannel {
        try await Task.detached(priority: .userInitiated) {
            let obj = try self.decodeResult(homp_open_dm(userId))
            return try self.decode(DiscordChannel.self, from: obj["channel"])
        }.value
    }

    func fetchPins(channelId: String) async throws -> [DiscordMessage] {
        try await Task.detached(priority: .userInitiated) {
            let obj = try self.decodeResult(homp_fetch_pins(channelId))
            return try self.decode([DiscordMessage].self, from: obj["messages"])
        }.value
    }

    func setPinned(channelId: String, messageId: String, pinned: Bool) async throws {
        try await Task.detached(priority: .userInitiated) {
            _ = try self.decodeResult(homp_set_pinned(channelId, messageId, pinned))
        }.value
    }

    func ackMessage(channelId: String, messageId: String) {
        Task.detached(priority: .utility) {
            _ = try? self.decodeResult(homp_ack_message(channelId, messageId))
        }
    }

    func searchMessages(guildId: String?, channelId: String?, query: String) async throws -> (Int, [DiscordMessage]) {
        try await Task.detached(priority: .userInitiated) {
            let obj = try self.decodeResult(homp_search_messages(guildId, channelId, query))
            let total = (obj["total"] as? NSNumber)?.intValue ?? 0
            let msgs = try self.decode([DiscordMessage].self, from: obj["messages"])
            return (total, msgs)
        }.value
    }

    // MARK: - Plugins

    func listPlugins() throws -> [PluginInfo] {
        let obj = try decodeResult(homp_plugins_list())
        return try decode([PluginInfo].self, from: obj["plugins"])
    }

    func setPluginEnabled(id: String, enabled: Bool) throws -> [PluginInfo] {
        let obj = try decodeResult(homp_plugin_set_enabled(id, enabled))
        return try decode([PluginInfo].self, from: obj["plugins"])
    }

    func setPluginSetting(id: String, key: String, value: PluginSettingValue) throws -> [PluginInfo] {
        let encoded = try JSONEncoder().encode(value)
        let str = String(data: encoded, encoding: .utf8) ?? "null"
        let obj = try decodeResult(homp_plugin_set_setting(id, key, str))
        return try decode([PluginInfo].self, from: obj["plugins"])
    }

    func messageActions(for message: DiscordMessage) -> [PluginMessageAction] {
        guard let data = try? JSONEncoder().encode(message),
              let str = String(data: data, encoding: .utf8),
              let obj = try? decodeResult(homp_plugin_message_actions(str)),
              let actions = try? decode([PluginMessageAction].self, from: obj["actions"]) else {
            return []
        }
        return actions
    }

    struct ActionResult {
        let kind: String
        let url: String?
        let message: DiscordMessage?
    }

    func runMessageAction(pluginId: String, actionId: String, message: DiscordMessage) throws -> ActionResult {
        let data = try JSONEncoder().encode(message)
        let str = String(data: data, encoding: .utf8) ?? "{}"
        let obj = try decodeResult(homp_plugin_run_message_action(pluginId, actionId, str))
        let outcome = obj["outcome"] as? [String: Any] ?? [:]
        let kind = outcome["kind"] as? String ?? "nothing"
        let url = outcome["url"] as? String
        let updated = try? decode(DiscordMessage.self, from: obj["message"])
        return ActionResult(kind: kind, url: url, message: updated)
    }

    // MARK: - Themes

    func themeConfig() throws -> ThemeConfigDTO {
        let obj = try decodeResult(homp_theme_get_config())
        return try decode(ThemeConfigDTO.self, from: obj["config"])
    }

    func applyThemeSource(_ source: String?, base: String) async throws -> ThemeTranslationResult {
        try await Task.detached(priority: .userInitiated) {
            let obj = try self.decodeResult(homp_theme_apply_source(source, base))
            return try self.decode(ThemeTranslationResult.self, from: obj)
        }.value
    }

    func applyThemeCSS(_ css: String, base: String, quickCSS: String?, source: String?) throws -> ThemeTranslationResult {
        let obj = try decodeResult(homp_theme_apply_css(css, base, quickCSS, source))
        return try decode(ThemeTranslationResult.self, from: obj)
    }

    func saveLocalTheme(filename: String, css: String) throws {
        _ = try decodeResult(homp_theme_save_local(filename, css))
    }

    func listLocalThemes() throws -> [LocalThemeItem] {
        let obj = try decodeResult(homp_theme_list_local())
        return try decode([LocalThemeItem].self, from: obj["themes"])
    }

    func deleteLocalTheme(filename: String) throws {
        _ = try decodeResult(homp_theme_delete_local(filename))
    }
}

struct CommerceSummary: Decodable {
    struct Plan: Decodable {
        let status: Int?
        let end: String?
        var label: String {
            switch status {
            case 1: return "Активна"
            case 2: return "Прострочена"
            case 3: return "Скасована"
            case 4: return "Завершена"
            case 5: return "Неактивна"
            case 6: return "Призупинена"
            default: return "Перевір у Discord"
            }
        }
    }
    struct Product: Decodable, Identifiable {
        var id: String
        var name: String
        var picture: URL?
        var regular: String?
        var nitro: String?
    }
    var products: [Product]?
    var monthly: String?
    var plans: [Plan]?
    var count: Int?
    var used: Int?
}

extension HompCoreBridge {
    enum AccountPage: UInt32 { case basic, nitro, subscriptions, boosts, gifts, shop }
    func summary(_ page: AccountPage) async throws -> CommerceSummary {
        try await Task.detached(priority: .userInitiated) {
            let response = try self.decodeResult(homp_account_page(page.rawValue))
            return try self.decode(CommerceSummary.self, from: response["summary"])
        }.value
    }
}
