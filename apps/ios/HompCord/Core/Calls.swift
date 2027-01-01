import AVFoundation
import Foundation
import UIKit

struct CallState {
    var channel: DiscordChannel?
    var connected = false
    var muted = false
    var deaf = false
    var speaker = true
    var stream: Media = .none
    enum Media {
        case none, requesting, publishing, sharing, loading, watching
        var broadcasting: Bool { self == .requesting || self == .publishing || self == .sharing }
    }
}

extension HompStore {
    func offerCall(_ channel: DiscordChannel) {
        guard mode == .live else {
            toastInfo = "Для дзвінків і трансляцій увійдіть у Discord. У демо мікрофон вимкнений."
            return
        }
        guard call.channel == nil, permissionRequest == nil else {
            toastInfo = "Спочатку завершіть поточний дзвінок."
            return
        }
        pendingCall = channel
    }

    func joinCall(_ channel: DiscordChannel, answer: Bool = false) {
        guard mode == .live, connection == .connected, receivedReady,
              call.channel == nil, permissionRequest == nil else { return }
        let request = UUID()
        permissionRequest = request
        let session = AVAudioSession.sharedInstance()
        session.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self, self.permissionRequest == request else { return }
                self.permissionRequest = nil
                guard granted else {
                    self.toastError = "Дозвольте доступ до мікрофона в параметрах iPhone для HompCord."
                    return
                }
                guard self.mode == .live, self.connection == .connected,
                      UIApplication.shared.applicationState != .background,
                      !answer || self.incoming?.id == channel.id else { return }
                do {
                    try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .defaultToSpeaker])
                    try session.setPreferredSampleRate(48000)
                    try session.setActive(true)
                    var data: [String: Any] = ["action":"join", "channel":channel.id,
                        "ring":channel.isDM && !answer && !self.ongoingDMs.contains(channel.id)]
                    if let guild = channel.guildId { data["guild"] = guild }
                    try HompCoreBridge.shared.call(data)
                    self.call = CallState(channel: channel)
                    self.incoming = nil
                } catch {
                    try? session.setActive(false, options: [.notifyOthersOnDeactivation])
                    self.toastError = error.localizedDescription
                }
            }
        }
    }

    func decline(_ channel: DiscordChannel) {
        incoming = nil
        permissionRequest = nil
        try? HompCoreBridge.shared.call(["action":"decline", "channel":channel.id])
    }

    func toggleSpeaker() {
        do {
            let session = AVAudioSession.sharedInstance()
            let next = !call.speaker
            try session.setCategory(.playAndRecord, mode: .voiceChat,
                                    options: next ? [.allowBluetooth, .defaultToSpeaker] : [.allowBluetooth])
            try session.overrideOutputAudioPort(next ? .speaker : .none)
            call.speaker = next
        } catch { toastError = error.localizedDescription }
    }

    func controls(mute: Bool, deaf: Bool) {
        do {
            try HompCoreBridge.shared.call(["action":"controls", "mute":mute, "deaf":deaf])
            call.muted = mute
            call.deaf = deaf
        } catch {
            leaveCall()
            toastError = error.localizedDescription
        }
    }

    func leaveCall() {
        permissionRequest = nil
        pendingCall = nil
        capture.stop()
        guard call.channel != nil else { return }
        try? HompCoreBridge.shared.call(["action":"leave"])
        call = CallState()
        // CPAL closes its audio units on a worker. Retry after it drains.
        let session = AVAudioSession.sharedInstance()
        do { try session.setActive(false, options: [.notifyOthersOnDeactivation]) }
        catch {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard let self, self.call.channel == nil, self.permissionRequest == nil else { return }
                try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            }
        }
    }

    func resetCalls() {
        leaveCall()
        incoming = nil
        liveStreams.removeAll()
        ongoingDMs.removeAll()
    }

    func handleMedia(_ event: [String: Any]) {
        guard let channel = event["channel"] as? String, call.channel?.id == channel else { return }
        switch event["state"] as? String {
        case "connected": call.connected = true
        case "failed":
            leaveCall()
            toastError = "Голосове з’єднання з Discord перервано. Перевірте доступ до каналу й мережу."
        case "ended": leaveCall()
        case "ring-failed": toastInfo = "Discord не вдалося сповістити співрозмовника."
        case "sharing":
            if call.stream == .publishing { call.stream = .sharing }
        case "watching":
            if call.stream == .loading { call.stream = .watching }
        case "stream-ended", "stream-failed":
            capture.stop()
            call.stream = .none
            if event["state"] as? String == "stream-failed" {
                toastError = "Не вдалося підключитися до Go Live."
            }
        default: break
        }
    }

    func watch(_ user: String) {
        guard call.connected, call.stream == .none, liveStreams[user] == call.channel?.id else { return }
        do {
            try HompCoreBridge.shared.call(["action":"watch", "user":user])
            call.stream = .loading
        } catch { toastError = error.localizedDescription }
    }

    func broadcast() {
        guard call.connected, call.stream == .none else { return }
        call.stream = .requesting
        capture.start { [weak self] width, height in
            guard let self, self.call.stream == .requesting else { return }
            do {
                try HompCoreBridge.shared.call(["action":"share","width":width,"height":height])
                self.call.stream = .publishing
            } catch { self.stopMedia(); self.toastError = error.localizedDescription }
        } failure: { [weak self] in
            self?.stopMedia()
            self?.toastError = "Показ екрана недоступний або його скасовано."
        }
    }

    func stopBroadcast() {
        if call.stream.broadcasting { stopMedia() }
    }

    func stopMedia() {
        capture.stop()
        if call.stream != .none { try? HompCoreBridge.shared.call(["action":"stop"]) }
        call.stream = .none
    }

    func observeCalls(_ name: String, _ data: [String: Any]) {
        func voice(_ state: [String: Any]) {
            guard let user = state["user_id"] as? String, user != currentUser?.id else { return }
            let channel = state["channel_id"] as? String
            if state["self_stream"] as? Bool == true { liveStreams[user] = channel }
            else if liveStreams[user] != nil { liveStreams[user] = nil }
        }
        func states(_ d: [String: Any]) {
            (d["voice_states"] as? [[String: Any]])?.forEach(voice)
        }
        switch name {
        case "READY", "READY_SUPPLEMENTAL":
            (data["guilds"] as? [[String: Any]])?.forEach(states)
        case "GUILD_CREATE": states(data)
        case "VOICE_STATE_UPDATE": voice(data)
        case "CALL_CREATE", "CALL_UPDATE", "CALL_DELETE":
            guard let id = data["channel_id"] as? String else { return }
            states(data)
            if name == "CALL_DELETE" {
                ongoingDMs.remove(id)
                liveStreams = liveStreams.filter { $0.value != id }
            } else { ongoingDMs.insert(id) }
            if name != "CALL_DELETE", call.channel == nil, let me = currentUser?.id,
               (data["ringing"] as? [String])?.contains(me) == true,
               let dm = privateChannels.first(where: { $0.id == id }),
               dm.recipients?.contains(where: { isUserBlocked($0.id) }) != true {
                incoming = dm
            } else if incoming?.id == id { incoming = nil }
        default: break
        }
    }
}
