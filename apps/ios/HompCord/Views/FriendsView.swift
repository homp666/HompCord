import SwiftUI

struct FriendsView: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var search = ""
    @State private var activeDM: DiscordChannel?
    @State private var showGlobalSearch = false

    private var friends: [RelationshipLite] {
        store.relationships
            .filter { $0.type == 1 }
            .filter { rel in
                guard !search.isEmpty else { return true }
                let user = rel.user ?? store.usersById[rel.id]
                let hay = "\(user?.displayName ?? "") \(user?.username ?? "")".lowercased()
                return hay.contains(search.lowercased())
            }
    }

    var body: some View {
        NavigationStack {
            List {
                if friends.isEmpty {
                    Text("Друзів за запитом не знайдено.")
                        .foregroundStyle(palette.textMuted)
                        .listRowBackground(palette.bgCard)
                } else {
                    Section("Друзі (\(friends.count))") {
                        ForEach(friends) { rel in
                            let user = rel.user ?? store.usersById[rel.id]
                            let status = store.presences[rel.id]?.status ?? "offline"
                            HStack(spacing: 12) {
                                ZStack(alignment: .bottomTrailing) {
                                    AvatarView(user: user, size: 38)
                                    Circle()
                                        .fill(statusColor(status))
                                        .frame(width: 11, height: 11)
                                        .overlay(Circle().stroke(palette.bgCard, lineWidth: 2))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(user?.displayName ?? "Друг")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.headerPrimary)
                                    Text(store.presences[rel.id]?.customText ?? "@\(user?.username ?? "")")
                                        .font(.caption2)
                                        .foregroundStyle(palette.textMuted)
                                }
                                Spacer()
                                Button {
                                    Task {
                                        if let dm = await store.openDM(with: rel.id) {
                                            activeDM = dm
                                        }
                                    }
                                } label: {
                                    Image(systemName: "bubble.left.fill")
                                        .foregroundStyle(palette.accent)
                                        .padding(8)
                                        .background(palette.inputBg, in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                            .listRowBackground(palette.bgCard)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                store.activeProfileRequest = .init(userId: rel.id, guildId: nil)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bgPrimary)
            .listStyle(.plain)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    DesktopHeader(title: "Друзі", glyph: "\u{F100C}")
                        .overlay(alignment: .trailing) {
                            Button { showGlobalSearch = true } label: {
                                DesktopIcon("\u{E721}", "Пошук повідомлень").foregroundStyle(palette.textMuted)
                            }
                        }
                    DesktopSearch(query: $search, prompt: "Пошук друзів").padding(12)
                }.background(palette.bgPrimary)
            }
            .navigationDestination(isPresented: Binding(
                get: { activeDM != nil },
                set: { if !$0 { activeDM = nil } }
            )) {
                if let dm = activeDM {
                    ChatView(channel: dm, draft: store.draft(for: dm.id))
                }
            }
            .sheet(isPresented: $showGlobalSearch) {
                SearchSheet(guildId: nil, channelId: nil) { _ in }
                    .environmentObject(store)
                    .environment(\.hompPalette, palette)
            }
        }
    }
}
