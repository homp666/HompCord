import SwiftUI

struct UserProfileSheet: View {
    let userId: String
    let guildId: String?

    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var profile: UserProfileData?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let p = profile {
                    VStack(alignment: .leading, spacing: 16) {
                        // Banner / accent header
                        ZStack(alignment: .bottomLeading) {
                            Rectangle()
                                .fill(p.userProfile?.accentColor.map { Color(hexRGB: $0) } ?? palette.accent)
                                .frame(height: 92)
                            AvatarView(user: p.user, size: 78)
                                .overlay(Circle().stroke(palette.bgPrimary, lineWidth: 5))
                                .padding(.leading, 16)
                                .offset(y: 34)
                        }
                        .padding(.bottom, 34)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(p.guildMember?.nick ?? p.user.displayName)
                                    .font(.title2.bold())
                                    .foregroundStyle(palette.headerPrimary)
                                if p.user.isBot {
                                    Text("APP")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 4))
                                        .foregroundStyle(.white)
                                }
                            }
                            Text("@\(p.user.username)")
                                .font(.subheadline)
                                .foregroundStyle(palette.textMuted)
                            if let pronouns = p.userProfile?.pronouns, !pronouns.isEmpty {
                                Text(pronouns)
                                    .font(.caption)
                                    .foregroundStyle(palette.textMuted)
                            }
                        }
                        .padding(.horizontal, 16)

                        if p.user.id != store.currentUser?.id {
                            Button {
                                Task {
                                    if await store.openDM(with: p.user.id) != nil {
                                        dismiss()
                                    }
                                }
                            } label: {
                                Label("Написати повідомлення", systemImage: "bubble.left.fill")
                                    .fontWeight(.semibold)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 12))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 16)
                        }

                        if let bio = p.userProfile?.bio, !bio.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("ПРО МЕНЕ")
                                    .font(.caption2.bold())
                                    .foregroundStyle(palette.textMuted)
                                Text(MarkdownRenderer.render(bio, palette: palette, revealSpoilers: true, userNames: store.userNamesMap()))
                                    .font(.subheadline)
                                    .foregroundStyle(palette.textNormal)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.bgCard, in: RoundedRectangle(cornerRadius: 14))
                            .padding(.horizontal, 16)
                        }

                        if let mutual = p.mutualGuilds, !mutual.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("СПІЛЬНІ СЕРВЕРИ (\(mutual.count))")
                                    .font(.caption2.bold())
                                    .foregroundStyle(palette.textMuted)
                                ForEach(mutual) { mg in
                                    let name = store.guilds.first(where: { $0.id == mg.id })?.name ?? "Сервер \(mg.id)"
                                    HStack(spacing: 8) {
                                        Image(systemName: "server.rack")
                                            .foregroundStyle(palette.accent)
                                        Text(name)
                                            .font(.subheadline)
                                            .foregroundStyle(palette.textNormal)
                                    }
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.bgCard, in: RoundedRectangle(cornerRadius: 14))
                            .padding(.horizontal, 16)
                        }
                    }
                    .padding(.bottom, 24)
                } else if let error {
                    Text(error)
                        .foregroundStyle(palette.danger)
                        .padding(24)
                } else {
                    ProgressView("Завантаження профілю…")
                        .padding(48)
                }
            }
            .background(palette.bgPrimary)
            .navigationTitle("Профіль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .task {
                do {
                    profile = try await HompCoreBridge.shared.fetchUserProfile(userId: userId, guildId: guildId)
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }
}
