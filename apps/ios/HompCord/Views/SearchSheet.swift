import SwiftUI

struct SearchSheet: View {
    let guildId: String?
    let channelId: String?
    let onSelect: (DiscordMessage) -> Void

    @Environment(\.hompPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [DiscordMessage] = []
    @State private var total = 0
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                if searching {
                    ProgressView().frame(maxWidth: .infinity)
                } else if results.isEmpty {
                    Text(query.isEmpty ? "Введіть запит для пошуку повідомлень." : "Нічого не знайдено.")
                        .foregroundStyle(palette.textMuted)
                } else {
                    Section("Знайдено: \(total)") {
                        ForEach(results) { msg in
                            Button {
                                onSelect(msg)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(msg.displayName)
                                            .font(.subheadline.bold())
                                            .foregroundStyle(palette.headerPrimary)
                                        Spacer()
                                        Text(MarkdownRenderer.formatTimestamp(msg.timestamp))
                                            .font(.caption2)
                                            .foregroundStyle(palette.textMuted)
                                    }
                                    Text(msg.content)
                                        .font(.caption)
                                        .foregroundStyle(palette.textNormal)
                                        .lineLimit(3)
                                }
                            }
                            .listRowBackground(palette.bgCard)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bgPrimary)
            .searchable(text: $query, prompt: "Пошук повідомлень")
            .onSubmit(of: .search) {
                Task { await runSearch() }
            }
            .navigationTitle("Пошук")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Знайти") {
                        Task { await runSearch() }
                    }
                }
            }
        }
    }

    private func runSearch() async {
        searching = true
        defer { searching = false }
        if let (t, msgs) = try? await HompCoreBridge.shared.searchMessages(guildId: guildId, channelId: channelId, query: query) {
            total = t
            results = msgs
        }
    }
}
