import SwiftUI
import WebKit

struct LoginWebViewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hompPalette) private var palette
    @State private var noteText: String?
    @State private var isLoading = true
    @State private var reload = 0

    let onSignedIn: (String) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let noteText {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                        Text(noteText)
                            .font(.caption)
                    }
                    .foregroundStyle(.white)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.accent.opacity(0.9))
                }
                ZStack {
                    HardenedLoginWebView(
                        isLoading: $isLoading,
                        noteText: $noteText,
                        onToken: onSignedIn
                    )
                    .id(reload)
                    if isLoading {
                        ProgressView("Завантаження discord.com…")
                            .padding(20)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            .background(palette.bgPrimary)
            .navigationTitle("Вхід у Discord")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Оновити") {
                        noteText = nil
                        isLoading = true
                        reload += 1
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Скасувати") { dismiss() }
                }
            }
        }
    }
}

private struct HardenedLoginWebView: UIViewRepresentable {
    @Binding var isLoading: Bool
    @Binding var noteText: String?
    let onToken: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, noteText: $noteText, onToken: onToken)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "hompLogin")

        if let script = try? HompCoreBridge.shared.loginHandoffJS(
            capability: context.coordinator.capability,
            answerFn: context.coordinator.answerFn
        ) {
            let userScript = WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            controller.addUserScript(userScript)
        }
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.2 Mobile/15E148 Safari/604.1"
        context.coordinator.webView = webView

        if let url = URL(string: "https://discord.com/login") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let capability: String = Coordinator.randomHex(bytes: 16)
        let answerFn: String = "hompAns" + Coordinator.randomHex(bytes: 6)

        private let isLoading: Binding<Bool>
        private let noteText: Binding<String?>
        private let onToken: (String) -> Void

        weak var webView: WKWebView?
        private var currentPageLoad: String = ""
        private var activeCalls: Set<String> = []
        private var delivered = false

        init(isLoading: Binding<Bool>, noteText: Binding<String?>, onToken: @escaping (String) -> Void) {
            self.isLoading = isLoading
            self.noteText = noteText
            self.onToken = onToken
        }

        private static func randomHex(bytes: Int) -> String {
            var buf = [UInt8](repeating: 0, count: bytes)
            _ = SecRandomCopyBytes(kSecRandomDefault, buf.count, &buf)
            return buf.map { String(format: "%02x", $0) }.joined()
        }

        private func isAllowedURL(_ url: URL) -> Bool {
            guard url.scheme == "https", url.user == nil, url.password == nil,
                  let host = url.host?.lowercased() else {
                return url.absoluteString == "about:blank"
            }
            return host == "discord.com"
                || host == "hcaptcha.com" || host.hasSuffix(".hcaptcha.com")
                || host == "challenges.cloudflare.com"
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async { self.isLoading.wrappedValue = false }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            self.webView(webView, didFail: navigation, withError: error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            guard (error as NSError).code != NSURLErrorCancelled else { return }
            DispatchQueue.main.async {
                self.isLoading.wrappedValue = false
                self.noteText.wrappedValue = error.localizedDescription
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if isAllowedURL(url) {
                decisionHandler(.allow)
            } else {
                if url.scheme == "https" {
                    UIApplication.shared.open(url)
                }
                decisionHandler(.cancel)
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url, url.scheme == "https" {
                UIApplication.shared.open(url)
            }
            return nil
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            // Reject subframes and web content outside the expected HTTPS origin.
            let origin = message.frameInfo.securityOrigin
            guard let webView, message.webView === webView, message.frameInfo.isMainFrame,
                  origin.protocol == "https", origin.host.lowercased() == "discord.com",
                  origin.port == 0 || origin.port == 443 else { return }
            guard message.name == "hompLogin", let raw = message.body as? String, !delivered else { return }

            if raw.hasPrefix("page:" + capability) {
                currentPageLoad = String(raw.dropFirst(("page:" + capability).count))
                activeCalls.removeAll()
                return
            }
            if raw.hasPrefix("cancel:" + capability) {
                let id = String(raw.dropFirst(("cancel:" + capability).count))
                activeCalls.remove(id)
                return
            }
            if raw.hasPrefix("note:" + capability) {
                let msg = String(raw.dropFirst(("note:" + capability).count))
                DispatchQueue.main.async { self.noteText.wrappedValue = msg }
                return
            }
            if raw.hasPrefix("diag:" + capability) {
                return // diagnostics intentionally kept out of logs containing credentials
            }
            if raw.hasPrefix("env:" + capability) {
                let payload = String(raw.dropFirst(("env:" + capability).count))
                if let data = payload.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let langs = obj["languages"] as? [String] ?? []
                    let zone = obj["zone"] as? String ?? TimeZone.current.identifier
                    try? HompCoreBridge.shared.setIdentity(languages: langs, timezone: zone)
                }
                return
            }
            if raw.hasPrefix("api:" + capability) {
                let jsonText = String(raw.dropFirst(("api:" + capability).count))
                guard let data = jsonText.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let callId = obj["id"] as? String,
                      callId.hasPrefix(currentPageLoad + "-"),
                      !activeCalls.contains(callId),
                      activeCalls.count < 24 else { return }

                activeCalls.insert(callId)
                Task {
                    let outcome = await HompCoreBridge.shared.loginPageRequest(obj)
                    await MainActor.run {
                        guard !self.delivered, self.activeCalls.remove(callId) != nil else { return }
                        switch outcome {
                        case .held(let token, _, _):
                            self.delivered = true
                            self.activeCalls.removeAll()
                            self.sendAnswer(id: callId, payload: ["held": true])
                            self.onToken(token)
                        case .answer(let answer):
                            self.sendAnswer(id: callId, payload: answer)
                        case .error:
                            self.sendAnswer(id: callId, payload: ["error": true])
                        }
                    }
                }
                return
            }
            if raw.hasPrefix(capability) {
                let token = String(raw.dropFirst(capability.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if token.count >= 16 && token.count <= 2048 && !token.contains(where: \.isWhitespace) {
                    delivered = true
                    activeCalls.removeAll()
                    onToken(token)
                }
            }
        }

        private func sendAnswer(id: String, payload: [String: Any]) {
            guard let idData = try? JSONSerialization.data(withJSONObject: [id]),
                  let idWrapped = String(data: idData, encoding: .utf8),
                  let bodyData = try? JSONSerialization.data(withJSONObject: payload),
                  let bodyJSON = String(data: bodyData, encoding: .utf8) else { return }
            let safeJS = "if (typeof window[\"\(answerFn)\"] === \"function\") { window[\"\(answerFn)\"]((\(idWrapped))[0], \(bodyJSON)); }"
            webView?.evaluateJavaScript(safeJS, completionHandler: nil)
        }
    }
}
