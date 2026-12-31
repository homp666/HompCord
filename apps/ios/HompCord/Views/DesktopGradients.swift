import Foundation

struct DesktopGradient: Codable {
    struct Stop: Codable {
        let rgb: UInt32
        let location: Double
    }
    let name: String
    let angle: Double
    let stops: [Stop]
    static let all: [DesktopGradient] = {
        guard let source = hc_gradient_presets() else { return [] }
        let data = Data(String(cString: source).utf8)
        return (try? JSONDecoder().decode([DesktopGradient].self, from: data)) ?? []
    }()
}
