import AVFoundation
import SwiftUI

struct CallBar: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var confirmScreen = false
    @State private var expanded = true
    @State private var fullscreen = false

    var body: some View {
        VStack(spacing: 0) {
            if let channel = store.call.channel {
                active(channel)
            } else if let dm = store.incoming {
                HStack {
                    Image(systemName: "phone.arrow.down.left")
                    Text(dm.displayTitle).lineLimit(1)
                    Spacer()
                    Button("Прийняти") { store.joinCall(dm, answer: true) }.tint(.green)
                    Button("Відхилити", role: .destructive) { store.decline(dm) }
                }.padding(12)
            }
        }
        .background(palette.bgFloating)
        .foregroundStyle(palette.textNormal)
        .alert("Голосовий зв’язок", isPresented: Binding(
            get: { store.pendingCall != nil }, set: { if !$0 { store.pendingCall = nil } }
        ), presenting: store.pendingCall) { channel in
            Button(channel.isDM ? "Подзвонити" : "Приєднатися") { store.joinCall(channel) }
            Button("Скасувати", role: .cancel) {}
        } message: { channel in
            Text("\(channel.displayTitle) · Буде ввімкнено мікрофон.")
        }
        .alert("Почати Go Live?", isPresented: $confirmScreen) {
            Button("Показати HompCord") { store.broadcast() }
            Button("Скасувати", role: .cancel) {}
        } message: {
            Text("Учасники побачать увесь вміст HompCord, зокрема відкриті чати. При згортанні показ зупиниться.")
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            if let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               AVAudioSession.InterruptionType(rawValue: raw) == .began { store.leaveCall() }
        }
        .onChange(of: store.call.stream) { state in
            if state != .watching { fullscreen = false }
        }
        .fullScreenCover(isPresented: $fullscreen) {
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                GoLiveVideo()
                Button("Закрити") { fullscreen = false }.padding().background(.ultraThinMaterial, in: Capsule())
            }
        }
    }

    private func active(_ channel: DiscordChannel) -> some View {
        let call = store.call
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button { expanded.toggle() } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.up")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(call.connected ? "Голос підключено" : "З’єднання…")
                            .foregroundStyle(call.connected ? Color.green : .orange)
                        Text(channel.displayTitle).foregroundStyle(palette.textMuted).lineLimit(1)
                    }.font(.caption.bold())
                }
                Spacer(minLength: 0)
                icon("phone.down.fill", "Завершити", true) { store.leaveCall() }
            }
            if expanded {
                if call.stream == .watching && !fullscreen {
                    GoLiveVideo().frame(maxHeight: 180).onTapGesture { fullscreen = true }
                }
                HStack(spacing: 8) {
                    icon(call.muted || call.deaf ? "mic.slash.fill" : "mic.fill", "Мікрофон", call.muted || call.deaf) {
                        store.controls(mute: !call.muted, deaf: call.deaf)
                    }.disabled(call.deaf)
                    icon(call.deaf ? "speaker.slash.fill" : "headphones", "Звук", call.deaf) {
                        store.controls(mute: call.muted, deaf: !call.deaf)
                    }
                    icon(call.speaker ? "speaker.wave.3.fill" : "iphone", "Гучномовець", false) { store.toggleSpeaker() }
                    Spacer(minLength: 0)
                    if call.stream == .none {
                        let users = store.liveStreams.filter { $0.value == channel.id }.keys.sorted()
                        if !users.isEmpty {
                            Menu {
                                ForEach(users, id: \.self) { user in
                                    Button(store.usersById[user]?.displayName ?? user) { store.watch(user) }
                                }
                            } label: {
                                Label("LIVE", systemImage: "play.fill").font(.caption.bold()).foregroundStyle(.red)
                            }.disabled(!call.connected)
                        }
                        icon("rectangle.on.rectangle", "Показати екран", false) { confirmScreen = true }
                            .disabled(!call.connected)
                    } else {
                        icon("stop.fill", "Зупинити Go Live", true) { store.stopMedia() }
                    }
                }
            }
            if call.stream != .none {
                Button { store.stopMedia() } label: {
                    Label(status, systemImage: "stop.circle.fill")
                        .font(.caption.bold()).foregroundStyle(.white)
                        .padding(8).frame(maxWidth: .infinity).background(.red, in: Capsule())
                }
            }
        }.padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var status: String {
        switch store.call.stream {
        case .sharing: return "LIVE · Зупинити показ HompCord"
        case .watching: return "Завершити перегляд"
        case .requesting: return "Скасувати показ"
        default: return "Підключення до Go Live · Скасувати"
        }
    }

    private func icon(_ name: String, _ title: String, _ red: Bool, _ work: @escaping () -> Void) -> some View {
        Button(action: work) {
            Image(systemName: name).frame(width: 44, height: 40)
                .background(red ? Color.red : palette.bgSecondary, in: Capsule())
                .foregroundStyle(red ? Color.white : palette.textNormal)
        }.accessibilityLabel(title)
    }
}

private struct GoLiveVideo: View {
    @State private var picture: UIImage?
    var body: some View {
        ZStack {
            Color.black
            if let picture { Image(uiImage: picture).resizable().scaledToFit() }
            else { ProgressView().tint(.white) }
        }
        .task {
            var seq: UInt64 = 0
            var bytes = [UInt8](repeating: 0, count: 2560 * 2160 * 4)
            while !Task.isCancelled {
                var width: UInt32 = 0, height: UInt32 = 0
                let next = bytes.withUnsafeMutableBufferPointer {
                    homp_watch_frame(seq, $0.baseAddress, $0.count, &width, &height)
                }
                if next != 0 {
                    seq = next
                    let w = Int(width), h = Int(height)
                    let data = Data(bytes.prefix(w * h * 4))
                    if let provider = CGDataProvider(data: data as CFData),
                       let frame = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                                           bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
                        picture = UIImage(cgImage: frame)
                    }
                }
                try? await Task.sleep(nanoseconds: 41_666_667)
            }
        }
    }
}
