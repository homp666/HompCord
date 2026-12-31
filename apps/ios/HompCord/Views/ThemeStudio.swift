import SwiftUI

struct GradientPreset: Codable {
    var start: UInt32 = 0x6343db
    var middle: UInt32 = 0xb63462
    var end: UInt32 = 0xfb8759
    var angle: Double = 45
    var intensity: Double = 0.65
    var three = true
    var preset: DesktopGradient?

    init() {}
    init(_ item: DesktopGradient) {
        preset = item
        start = item.stops[0].rgb
        middle = item.stops[item.stops.count / 2].rgb
        end = item.stops[item.stops.count - 1].rgb
        three = item.stops.count > 2
        angle = (item.angle + 270).truncatingRemainder(dividingBy: 360)
        intensity = 1
    }

    var gradient: LinearGradient {
        let colors = three ? [start,middle,end] : [start,end]
        let radians = angle * .pi / 180
        let x = CGFloat(cos(radians)) / 2
        let y = CGFloat(sin(radians)) / 2
        let ramp = preset.map { item in
            Gradient(stops: item.stops.map { Gradient.Stop(color: Color(hexRGB: $0.rgb), location: CGFloat($0.location)) })
        } ?? Gradient(colors: colors.map { Color(hexRGB: $0) })
        return LinearGradient(gradient: ramp,
                              startPoint: UnitPoint(x:0.5-x,y:0.5-y),
                              endPoint: UnitPoint(x:0.5+x,y:0.5+y))
    }
    var background: some View {
        gradient.overlay(Color.black.opacity(1 - 0.45 * intensity))
    }
}

struct StudioBackground: View {
    @AppStorage("studio.active") private var active = Data()
    @Environment(\.hompPalette) private var palette
    var body: some View {
        if let preset = try? JSONDecoder().decode(GradientPreset.self,from:active) {
            preset.background
        } else {
            palette.bgPrimary
        }
    }
}

struct ThemeStudio: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hompPalette) private var palette
    @AppStorage("studio.saved") private var saved = Data()
    @AppStorage("studio.active") private var active = Data()
    @AppStorage("studio.accent") private var accent = 0
    @State private var draft = GradientPreset()
    @State private var name = ""
    private var presets: [String:GradientPreset] {
        (try? JSONDecoder().decode([String:GradientPreset].self,from:saved)) ?? [:]
    }
    private func color(_ key: WritableKeyPath<GradientPreset,UInt32>) -> Binding<Color> {
        Binding(get:{ Color(hexRGB:draft[keyPath:key]) },set:{ color in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a) else { return }
            func byte(_ c: CGFloat) -> UInt32 { UInt32(min(255,max(0,(c * 255).rounded()))) }
            draft.preset = nil
            draft[keyPath:key] = (byte(r) << 16) | (byte(g) << 8) | byte(b)
        })
    }
    private var applied: GradientPreset? {
        try? JSONDecoder().decode(GradientPreset.self, from: active)
    }

    private func swatch(_ key: WritableKeyPath<GradientPreset, UInt32>, _ label: String) -> some View {
        VStack(spacing: 4) {
            ColorPicker(label, selection: color(key), supportsOpacity: false).labelsHidden()
            Text(String(format: "#%06X", draft[keyPath: key])).font(.caption.monospaced())
        }.frame(maxWidth: .infinity)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Theme Studio").font(.title3.bold())
                if applied != nil { Text("Активна").font(.caption).foregroundStyle(palette.textMuted) }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("#  Homp House").bold()
                Text("Так виглядатиме текст у вашому чаті.").font(.subheadline)
            }
            .foregroundStyle(.white).padding().frame(maxWidth: .infinity, alignment: .leading)
            .background(draft.background)
            HStack {
                swatch(\.start, "Початок")
                if draft.three { swatch(\.middle, "Середина") }
                swatch(\.end, "Кінець")
            }
            Toggle("Середній колір", isOn: Binding(get: { draft.three }, set: {
                draft.preset = nil
                draft.three = $0
            }))
            HStack {
                VStack(alignment: .leading) {
                    Text("Кут  \(Int(draft.angle))°")
                    Slider(value: $draft.angle, in: 0...360, step: 1)
                }
                VStack(alignment: .leading) {
                    Text("Інтенсивність  \(Int(draft.intensity * 100))%")
                    Slider(value: $draft.intensity, in: 0...1)
                }
            }.font(.caption)
            HStack {
                Button("Застосувати тему") {
                    active = (try? JSONEncoder().encode(draft)) ?? active
                    accent = Int(draft.start)
                }.buttonStyle(.borderedProminent).tint(Color(hexRGB: 0x5865F2))
                Button("Скасувати") { draft = applied ?? GradientPreset() }
                Button("Скинути") { active = Data(); accent = 0; draft = GradientPreset() }
            }.buttonStyle(.bordered).font(.caption)
            Divider()
            HStack {
                TextField("Назва теми", text: $name)
                Button("Зберегти тему") {
                    var next = presets
                    next[name] = draft
                    saved = (try? JSONEncoder().encode(next)) ?? saved
                }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (presets.count >= 12 && presets[name] == nil))
                Text("\(presets.count)/12").foregroundStyle(palette.textMuted)
            }.font(.subheadline)
        }
        .padding(14).background(palette.bgSecondary, in: RoundedRectangle(cornerRadius: 14))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                editor
                Text("Кольорові теми").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 10) {
                    ForEach(DesktopGradient.all, id: \.name) { item in
                        Button { draft = GradientPreset(item) } label: {
                            Circle().fill(GradientPreset(item).gradient).frame(width: 44, height: 44)
                                .overlay {
                                    if draft.preset?.name == item.name { Image(systemName: "checkmark").foregroundStyle(.white).shadow(radius: 3) }
                                }
                        }.accessibilityLabel(item.name)
                    }
                }
                ForEach(presets.keys.sorted(), id: \.self) { key in
                    HStack {
                        Button(key) { if let value = presets[key] { draft = value; name = key } }
                        Spacer()
                        Button("Видалити", role: .destructive) {
                            var next = presets
                            next.removeValue(forKey: key)
                            saved = (try? JSONEncoder().encode(next)) ?? saved
                        }
                    }
                }
            }.frame(maxWidth: 650).padding(14)
        }
        .background(palette.bgPrimary.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Button { dismiss() } label: { DesktopIcon("\u{E72B}", "Назад") }
                Text("Оформлення").font(.headline)
                Spacer()
            }
            .foregroundStyle(palette.textNormal).frame(height: 52).background(palette.bgSecondary)
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if let applied { draft = applied } }
    }
}
