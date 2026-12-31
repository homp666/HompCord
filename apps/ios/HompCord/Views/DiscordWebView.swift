import SwiftUI
import WebKit

/// Like Linux web_only, keep the whole session in a private web view.
/// Do not attach the native login bridge, user scripts or a custom user agent.
struct DiscordWebView: View {
    let close: () -> Void
    @State private var failed = false
    @State private var loading = true
    @State private var reload = 0
    @Environment(\.hompPalette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) { DesktopIcon("\u{E72B}", "До HompCord") }
                Spacer()
                Label("discord.com", systemImage: "globe").font(.subheadline.bold())
                Spacer()
                Button { retry() } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                }.accessibilityLabel("Оновити")
            }
            .foregroundStyle(palette.textNormal)
            .background(palette.bgSecondary)
            if failed {
                Spacer()
                Text("Не вдалося відкрити Discord").font(.headline)
                Button("Спробувати знову", action: retry).buttonStyle(.borderedProminent)
                Link("Відкрити в браузері", destination: DiscordPage.login).padding()
                Spacer()
            } else {
                DiscordPage(loading: $loading, failed: $failed)
                    .id(reload)
                    .overlay { if loading { ProgressView().controlSize(.large).allowsHitTesting(false) } }
            }
        }
        .background(palette.bgPrimary)
    }

    private func retry() {
        loading = true
        failed = false
        reload += 1
    }
}

private struct DiscordPage: UIViewRepresentable {
    static let login = URL(string: "https://discord.com/login")!
    @Binding var loading: Bool
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(owner: self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame: .zero, configuration: config)
        page.navigationDelegate = context.coordinator
        page.allowsBackForwardNavigationGestures = true
        page.load(URLRequest(url: Self.login, timeoutInterval: 30))
        return page
    }
    func updateUIView(_ page: WKWebView, context: Context) {}
    static func dismantleUIView(_ page: WKWebView, coordinator: Coordinator) {
        page.navigationDelegate = nil
        page.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let owner: DiscordPage
        init(owner: DiscordPage) { self.owner = owner }

        func webView(_ page: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            if action.targetFrame?.isMainFrame == false {
                decisionHandler(.allow)
                return
            }
            let https = url.scheme == "https" && url.user == nil && url.password == nil
            if https, url.host?.lowercased() == "discord.com", url.port == nil || url.port == 443,
               action.targetFrame != nil {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
                if https && action.navigationType == .linkActivated { UIApplication.shared.open(url) }
            }
        }

        func webView(_ page: WKWebView, didFinish navigation: WKNavigation!) {
            owner.loading = false
        }
        func webView(_ page: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { owner.failed = true }
        }
        func webView(_ page: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { owner.failed = true }
        }
        func webViewWebContentProcessDidTerminate(_ page: WKWebView) { owner.failed = true }
    }
}
