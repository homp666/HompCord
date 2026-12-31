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
    }
}
