import SwiftUI
import WebKit

/// Ephemeral WKWebView player restricted strictly to HompCord's allowlisted embed hosts.
struct EmbedPlayerSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hompPalette) private var palette

    private static let allowedHosts: Set<String> = [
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

    private var isAllowed: Bool {
        url.scheme == "https" && Self.allowedHosts.contains(url.host?.lowercased() ?? "")
    }

    var body: some View {
        NavigationStack {
            Group {
                if isAllowed {
                    EmbedWebViewRepresentable(url: url)
                        .background(.black)
                } else {
                    Text("Цей хост плеєра не входить до білого списку.")
                        .foregroundStyle(palette.danger)
                        .padding()
                }
            }
            .navigationTitle(url.host ?? "Плеєр")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if isAllowed {
                        Link(destination: url) {
                            Image(systemName: "safari")
                        }
                    }
                }
            }
        }
    }
}

private struct EmbedWebViewRepresentable: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
