import SwiftUI
import UIKit

final class ChatDraft: ObservableObject {
    @Published var text = ""
}

// Only the editor observes keystrokes. Re-laying out the chat history on every
// keypress also re-renders markdown and recalculates each message's actions.
struct ChatInput: View {
    @ObservedObject var draft: ChatDraft
    let channel: DiscordChannel
    let editing: Bool
    let hasAttachments: Bool
    let sending: Bool
    let send: () -> Void
    @Environment(\.hompPalette) private var palette
    @EnvironmentObject private var store: HompStore
    @State private var lastTypingSent: Date = .distantPast

    var body: some View {
        let enabled = hasAttachments || !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let prompt = channel.isDM ? "Написати \(channel.displayTitle)…" : "Написати в #\(channel.displayTitle)…"
        HStack(alignment: .bottom, spacing: 0) {
            DraftEditor(text: $draft.text, label: prompt, color: palette.textNormal)
                .overlay(alignment: .leading) {
                    if draft.text.isEmpty {
                        Text(prompt).font(.callout).lineLimit(1).foregroundStyle(palette.textMuted)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .onChange(of: draft.text) { value in
                    if store.mode == .live && !value.isEmpty && Date().timeIntervalSince(lastTypingSent) > 6 {
                        lastTypingSent = Date()
                        store.triggerTyping(channelId: channel.id)
                    }
                }
            Menu {
                ForEach(["👍","❤️","😂","🎉","🔥","👀","✨","🙂"], id: \.self) { emoji in
                    Button(emoji) { draft.text.append(emoji) }
                }
            } label: {
                DesktopIcon("\u{E76E}", "Емодзі").foregroundStyle(palette.textMuted)
            }
            Button(action: send) {
                Image(systemName: editing ? "checkmark" : "paperplane.fill")
                    .frame(width: 44, height: 44)
                    .foregroundStyle(enabled ? palette.accent : palette.textMuted.opacity(0.5))
            }
            .accessibilityLabel("Надіслати")
            .accessibilityIdentifier("chat.send")
            .disabled(!enabled || sending)
        }
    }
}

private struct DraftEditor: UIViewRepresentable {
    @Binding var text: String
    let label: String
    let color: Color

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        init(_ text: Binding<String>) { self.text = text }
        func textViewDidChange(_ view: UITextView) {
            text.wrappedValue = view.text
            view.invalidateIntrinsicContentSize()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($text) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .callout)
        view.adjustsFontForContentSizeCategory = true
        view.textContainer.lineFragmentPadding = 0
        view.textContainerInset = UIEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
        view.accessibilityIdentifier = "chat.draft"
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.text = $text
        view.accessibilityLabel = label
        view.textColor = UIColor(color)
        if view.markedTextRange == nil && view.text != text { view.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let maxHeight = 24 + (uiView.font?.lineHeight ?? 20) * 5
        return CGSize(width: width, height: max(44, min(height, maxHeight)))
    }
}
