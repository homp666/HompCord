import SwiftUI

struct PluginsView: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var query = ""
    @State private var pinnedOnly = false
    @State private var selectedPlugin: PluginInfo?

    private var filtered: [PluginInfo] {
        store.plugins.filter { p in
            if pinnedOnly && !store.pinnedPluginIds.contains(p.id) {
                return false
            }
            guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return true }
            let q = query.lowercased()
            return p.name.lowercased().contains(q)
                || p.description.lowercased().contains(q)
                || p.id.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                HStack(spacing: 8) {
                    DesktopSearch(query: $query, prompt: "Пошук плагінів")
                    Button { pinnedOnly.toggle() } label: {
                        Image(systemName: pinnedOnly ? "star.fill" : "star")
                            .foregroundStyle(pinnedOnly ? Color.yellow : palette.textMuted)
                            .frame(width: 44, height: 44)
                            .background(palette.bgSecondary, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .accessibilityLabel("Лише закріплені")
                    .buttonStyle(.plain)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                Section("Плагіни · \(filtered.count)/\(store.plugins.count)") {
                    ForEach(filtered) { plugin in
                        let pinned = store.pinnedPluginIds.contains(plugin.id)
                        HStack(alignment: .center, spacing: 10) {
                            Button {
                                store.togglePinPlugin(plugin.id)
                            } label: {
                                Image(systemName: pinned ? "star.fill" : "star")
                                    .foregroundStyle(pinned ? Color(hexRGB: 0xF0B232) : palette.textMuted)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(plugin.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.headerPrimary)
                                    if !plugin.settings.isEmpty {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.caption2)
                                            .foregroundStyle(palette.textMuted)
                                    }
                                }
                                Text(plugin.description)
                                    .font(.caption)
                                    .foregroundStyle(palette.textMuted)
                                    .lineLimit(2)
                                if let crashed = plugin.crashed {
                                    Text(crashed)
                                        .font(.caption2)
                                        .foregroundStyle(palette.danger)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedPlugin = plugin
                            }

                            Spacer()

                            Toggle("", isOn: Binding(
                                get: { plugin.enabled },
                                set: { store.setPluginEnabled(plugin.id, enabled: $0) }
                            ))
                            .labelsHidden()
                            .tint(palette.accent)
                        }
                        .padding(12)
                        .background(palette.bgSecondary, in: RoundedRectangle(cornerRadius: 10))
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                        .listRowSeparator(.hidden)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bgPrimary)
            .listStyle(.plain)
            .safeAreaInset(edge: .top, spacing: 0) { DesktopHeader(title: "Плагіни HompCord", glyph: "\u{EA86}") }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selectedPlugin) { plugin in
                PluginDetailSheet(pluginId: plugin.id)
                    .environmentObject(store)
                    .environment(\.hompPalette, palette)
            }
        }
    }
}

private struct PluginDetailSheet: View {
    let pluginId: String
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    private var plugin: PluginInfo? {
        store.plugins.first { $0.id == pluginId }
    }

    var body: some View {
        NavigationStack {
            List {
                if let p = plugin {
                    Section {
                        Text(p.description)
                            .font(.subheadline)
                            .foregroundStyle(palette.textNormal)
                            .listRowBackground(palette.bgCard)

                        if !p.authors.isEmpty {
                            HStack {
                                Text("Автори").foregroundStyle(palette.textMuted)
                                Spacer()
                                Text(p.authors.joined(separator: ", ")).foregroundStyle(palette.textNormal)
                            }
                            .font(.caption)
                            .listRowBackground(palette.bgCard)
                        }

                        if let vc = p.vencordEquivalent {
                            HStack {
                                Text("Аналог Vencord").foregroundStyle(palette.textMuted)
                                Spacer()
                                Text(vc).foregroundStyle(palette.accent)
                            }
                            .font(.caption)
                            .listRowBackground(palette.bgCard)
                        }

                        Toggle("Увімкнено", isOn: Binding(
                            get: { p.enabled },
                            set: { store.setPluginEnabled(p.id, enabled: $0) }
                        ))
                        .tint(palette.accent)
                        .listRowBackground(palette.bgCard)
                    }

                    if !p.settings.isEmpty {
                        Section("Налаштування") {
                            ForEach(p.settings) { def in
                                settingRow(pluginId: p.id, def: def)
                                    .listRowBackground(palette.bgCard)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bgPrimary)
            .navigationTitle(plugin?.name ?? "Плагін")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func settingRow(pluginId: String, def: PluginSettingDef) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch def.kind {
            case "bool":
                Toggle(def.label, isOn: Binding(
                    get: { def.value.boolValue },
                    set: { store.setPluginSetting(pluginId: pluginId, key: def.key, value: .bool($0)) }
                ))
                .tint(palette.accent)
                .foregroundStyle(palette.headerPrimary)

            case "number":
                let lo = def.min ?? 0
                let hi = def.max ?? 100
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(def.label).foregroundStyle(palette.headerPrimary)
                        Spacer()
                        Text(String(format: "%.1f", def.value.numberValue))
                            .foregroundStyle(palette.accent)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { def.value.numberValue },
                            set: { store.setPluginSetting(pluginId: pluginId, key: def.key, value: .number($0)) }
                        ),
                        in: lo...hi
                    )
                    .tint(palette.accent)
                }

            case "select":
                Picker(def.label, selection: Binding(
                    get: { def.value.textValue },
                    set: { store.setPluginSetting(pluginId: pluginId, key: def.key, value: .text($0)) }
                )) {
                    ForEach(def.options ?? []) { opt in
                        Text(opt.label).tag(opt.value)
                    }
                }
                .foregroundStyle(palette.headerPrimary)

            default:
                Text(def.label).font(.subheadline).foregroundStyle(palette.headerPrimary)
                if def.multiline == true {
                    TextEditor(text: Binding(
                        get: { def.value.textValue },
                        set: { store.setPluginSetting(pluginId: pluginId, key: def.key, value: .text($0)) }
                    ))
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 72)
                    .padding(6)
                    .background(palette.inputBg, in: RoundedRectangle(cornerRadius: 8))
                } else {
                    TextField(def.placeholder ?? "", text: Binding(
                        get: { def.value.textValue },
                        set: { store.setPluginSetting(pluginId: pluginId, key: def.key, value: .text($0)) }
                    ))
                    .textInputAutocapitalization(.never)
                    .padding(8)
                    .background(palette.inputBg, in: RoundedRectangle(cornerRadius: 8))
                }
            }

            if !def.description.isEmpty {
                Text(def.description)
                    .font(.caption2)
                    .foregroundStyle(palette.textMuted)
            }
        }
        .padding(.vertical, 3)
    }
}
