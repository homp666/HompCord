import SwiftUI

struct EntryView: View {
    @EnvironmentObject private var store: HompStore
    var body: some View {
        RustSurface(snapshot: MobileSnapshot()) { action in
            switch action {
            case "demo": store.startDemo()
            case "login": store.showLoginSheet = true
            default: break
            }
        }
        .overlay(alignment: .top) {
            GeometryReader { size in
                if size.size.height > 500 {
                    Image("hompcord").resizable().scaledToFit().frame(width: 64, height: 64)
                        .position(x: size.size.width / 2, y: size.size.height * 0.21 - 70)
                }
            }.allowsHitTesting(false)
        }
        .background(Color(hexRGB: 0x121214).ignoresSafeArea())
    }
}
