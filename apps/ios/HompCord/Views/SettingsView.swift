import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Binding var selectedTab: Int
    @State private var showStudio = false
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette

    @State private var themeURL = ""
    @State private var quickCSS = ""
    @State private var customStatusDraft = ""
    @State private var showCSSPicker = false
    @State private var isLoadingTheme = false
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            List {
                // Account section
                Section {
                    HStack(spacing: 12) {
                        AvatarView(user: store.currentUser, size: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.currentUser?.displayName ?? "Користувач")
                                .font(.headline)
                                .foregroundStyle(palette.headerPrimary)
                            Text(store.mode == .demo ? "Демо-режим (без входу)" : "@\(store.currentUser?.username ?? "")")
                                .font(.caption)
                                .foregroundStyle(palette.textMuted)
                        }
                    }
                    .listRowBackground(palette.bgCard)

                }
                Section {
                    Button { selectedTab = 2 } label: {
                        HStack(spacing: 0) {
                            DesktopIcon("\u{EA86}", "Плагіни")
                            Text("Плагіни HompCord")
                            Spacer()
                            DesktopIcon("\u{E76C}", "Відкрити")
                        }.foregroundStyle(palette.textNormal)
                    }
                    .listRowBackground(palette.bgSecondary)
                    Button { showStudio = true } label: {
                        HStack(spacing: 0) {
                            Image(systemName: "paintpalette.fill").frame(width: 44, height: 44)
                            Text("Оформлення")
                            Spacer()
                            Text("Theme Studio").font(.caption).foregroundStyle(palette.textMuted)
                            DesktopIcon("\u{E76C}", "Відкрити")
                        }.foregroundStyle(palette.textNormal)
                    }
                    .listRowBackground(palette.bgSecondary)
                } header: {
                    Text("HOMPCORD").font(.caption.bold()).foregroundStyle(Color(hexRGB: 0xff5939))
                }
                Section("Акаунт") {
                    Picker("Статус", selection: Binding(
                        get: { store.myStatus },
                        set: { store.updatePresence(status: $0, customText: store.myCustomText) }
                    )) {
                        Text("У мережі").tag("online")
                        Text("Неактивний").tag("idle")
                        Text("Не турбувати").tag("dnd")
                        Text("Невидимий").tag("invisible")
                    }
                    .listRowBackground(palette.bgCard)

                    HStack {
                        TextField("Власний статус…", text: $customStatusDraft)
                        Button("Зберегти") {
                            store.updatePresence(status: store.myStatus, customText: customStatusDraft)
                        }
                        .disabled(isLoadingTheme)
                    }
                    .listRowBackground(palette.bgCard)

                    Button(role: .destructive) {
                        confirmSignOut = true
                    } label: {
                        Label(store.mode == .demo ? "Вийти з демо" : "Вийти з акаунта", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .listRowBackground(palette.bgCard)
                }

                // Themes section
                Section("Зовнішній вигляд і теми") {
                    Picker("Базова тема", selection: Binding(
                        get: { store.themeConfig.base },
                        set: { newBase in
                            Task { await store.applyThemeSource(store.themeConfig.source, base: newBase) }
                        }
                    )) {
                        Text("Dark").tag("dark")
                        Text("Ash").tag("ash")
                        Text("Onyx").tag("onyx")
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(palette.bgCard)

                    VStack(alignment: .leading, spacing: 8) {
                        TextField("https://... .theme.css", text: $themeURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        HStack {
                            Button {
                                Task {
                                    isLoadingTheme = true
                                    await store.applyThemeSource(themeURL, base: store.themeConfig.base)
                                    isLoadingTheme = false
                                }
                            } label: {
                                if isLoadingTheme {
                                    ProgressView()
                                } else {
                                    Text("Завантажити CSS")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(themeURL.trimmingCharacters(in: .whitespaces).isEmpty || isLoadingTheme)

                            Spacer()

                            Button("Скинути") {
                                themeURL = ""
                                Task { await store.applyThemeSource(nil, base: store.themeConfig.base) }
                            }
                            .foregroundStyle(palette.danger)
                        }
                    }
                    .listRowBackground(palette.bgCard)

                    Button {
                        showCSSPicker = true
                    } label: {
                        Label("Імпортувати локальний .css файл…", systemImage: "doc.badge.plus")
                    }
                    .listRowBackground(palette.bgCard)

                    if !store.localThemes.isEmpty {
                        ForEach(store.localThemes) { item in
                            HStack {
                                Button {
                                    Task { await store.applyThemeSource("local:\(item.filename)", base: store.themeConfig.base) }
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(item.name).foregroundStyle(palette.headerPrimary)
                                        Text(item.filename).font(.caption2).foregroundStyle(palette.textMuted)
                                    }
                                }
                                Spacer()
                                if store.themeConfig.source == "local:\(item.filename)" {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accent)
                                }
                            }
                            .listRowBackground(palette.bgCard)
                            .swipeActions {
                                Button(role: .destructive) {
                                    store.deleteLocalTheme(filename: item.filename)
                                } label: {
                                    Label("Видалити", systemImage: "trash")
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("QuickCSS")
                            .font(.caption.bold())
                            .foregroundStyle(palette.textMuted)
                        TextEditor(text: $quickCSS)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 88)
                            .padding(6)
                            .background(palette.inputBg, in: RoundedRectangle(cornerRadius: 8))
                        Button("Застосувати QuickCSS") {
                            store.applyQuickCSS(quickCSS, base: store.themeConfig.base)
                        }
                        .buttonStyle(.bordered)
                    }
                    .listRowBackground(palette.bgCard)

                    if let res = store.themeResult, !res.mapped.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(res.mapped) { item in
                                    VStack(spacing: 4) {
                                        Circle()
                                            .fill(Color(rgbaBytes: item.color) ?? .clear)
                                            .frame(width: 24, height: 24)
                                            .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                                        Text(item.slot)
                                            .font(.system(size: 9))
                                            .foregroundStyle(palette.textMuted)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(palette.bgCard)
                    }
                }

                // Security section
                Section("Безпека") {
                    Toggle(isOn: Binding(
                        get: { store.appLockEnabled },
                        set: { store.setAppLockEnabled($0) }
                    )) {
                        Label("Блокування Face ID / код-паролем", systemImage: "faceid")
                    }
                    .tint(palette.accent)
                    .listRowBackground(palette.bgCard)

                    VStack(alignment: .leading, spacing: 4) {
                        Label("Сховище токенів: iOS Keychain", systemImage: "key.fill")
                            .font(.caption)
                            .foregroundStyle(palette.textNormal)
                        Label("Захист файлів: NSFileProtectionComplete", systemImage: "lock.doc.fill")
                            .font(.caption)
                            .foregroundStyle(palette.textNormal)
                    }
                    .listRowBackground(palette.bgCard)
                }

                // About section
                Section("Про HompCord") {
                    LabeledContent("Версія", value: "0.7.0 (10)")
                        .listRowBackground(palette.bgCard)
                    LabeledContent("Ядро", value: "Rust discord + homp_plugins")
                        .listRowBackground(palette.bgCard)
                    LabeledContent("Ліцензія", value: "PolyForm Noncommercial 1.0.0")
                        .listRowBackground(palette.bgCard)
                    Text("Неофіційний клієнт Discord. Голосові дзвінки, Go Live та офлайн-перекладач заплановані на етап 2.")
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                        .listRowBackground(palette.bgCard)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bgPrimary)
            .listStyle(.plain)
            .safeAreaInset(edge: .top, spacing: 0) { DesktopHeader(title: "Налаштування", glyph: "\u{E713}") }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showStudio) { ThemeStudio() }
            .onAppear {
                customStatusDraft = store.myCustomText
                #if targetEnvironment(simulator)
                if store.mode == .demo && ProcessInfo.processInfo.arguments.contains("--studio") { showStudio = true }
                #endif
                quickCSS = store.themeConfig.quickCss
                if let src = store.themeConfig.source, src.hasPrefix("https://") {
                    themeURL = src
                }
            }
            .fileImporter(isPresented: $showCSSPicker, allowedContentTypes: [UTType(filenameExtension: "css") ?? .plainText]) { result in
                if case .success(let url) = result {
                    guard url.startAccessingSecurityScopedResource() else { return }
                    defer { url.stopAccessingSecurityScopedResource() }
                    if let css = try? String(contentsOf: url, encoding: .utf8) {
                        Task { await store.importLocalTheme(filename: url.lastPathComponent, css: css) }
                    }
                }
            }
            .confirmationDialog(
                store.mode == .demo ? "Вийти з демо-режиму?" : "Вийти з акаунта Discord?",
                isPresented: $confirmSignOut,
                titleVisibility: .visible
            ) {
                Button("Вийти", role: .destructive) {
                    Task { await store.signOut() }
                }
                Button("Скасувати", role: .cancel) {}
            }
        }
    }
}
