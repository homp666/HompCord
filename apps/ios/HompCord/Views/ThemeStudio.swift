import SwiftUI

private struct GradientPreset: Codable {
    var start: UInt32 = 0x6343db
    var middle: UInt32 = 0xb63462
    var end: UInt32 = 0xfb8759
    var angle: Double = 45
    var intensity: Double = 0.65
    var three = true

    var gradient: LinearGradient {
        let colors = three ? [start,middle,end] : [start,end]
        let radians = angle * .pi / 180
        let x = CGFloat(cos(radians)) / 2
        let y = CGFloat(sin(radians)) / 2
        return LinearGradient(colors: colors.map { Color(hexRGB:$0) },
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
            draft[keyPath:key] = (byte(r) << 16) | (byte(g) << 8) | byte(b)
        })
    }
    var body: some View {
        Form {
            Section {
                VStack(alignment:.leading,spacing:8) {
                    Text("#  Homp House").bold()
                    Text("Так виглядатиме текст у вашому чаті.")
                }.foregroundStyle(.white).padding().frame(maxWidth:.infinity,alignment:.leading)
                    .background(draft.background).clipShape(RoundedRectangle(cornerRadius:16))
                ColorPicker("Початок",selection:color(\.start),supportsOpacity:false)
                Toggle("Третій колір",isOn:$draft.three)
                if draft.three { ColorPicker("Середина",selection:color(\.middle),supportsOpacity:false) }
                ColorPicker("Кінець",selection:color(\.end),supportsOpacity:false)
                Text("Кут · \(Int(draft.angle))°")
                Slider(value:$draft.angle,in:0...360,step:1)
                Text("Інтенсивність · \(Int(draft.intensity * 100))%")
                Slider(value:$draft.intensity,in:0...1)
                Button("Застосувати") {
                    active = (try? JSONEncoder().encode(draft)) ?? Data()
                    accent = Int(draft.start)
                }
                Button("Стандартне оформлення") { active = Data(); accent = 0; draft = GradientPreset() }
            }
            Section("Мої теми · \(presets.count)/12") {
                TextField("Назва теми",text:$name)
                Button("Зберегти тему") {
                    var next = presets
                    next[name] = draft
                    saved = (try? JSONEncoder().encode(next)) ?? saved
                }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || (presets.count >= 12 && presets[name] == nil))
                ForEach(presets.keys.sorted(),id:\.self) { key in
                    Button(key) { if let value = presets[key] { draft = value; name = key } }
                        .swipeActions {
                            Button("Видалити",role:.destructive) {
                                var next = presets
                                next.removeValue(forKey:key)
                                saved = (try? JSONEncoder().encode(next)) ?? saved
                            }
                        }
                }
            }
        }
        .navigationTitle("Theme Studio")
        .onAppear { if let preset = try? JSONDecoder().decode(GradientPreset.self,from:active) { draft = preset } }
    }
}
