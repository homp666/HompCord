import LocalAuthentication
import SwiftUI

struct AppLockView: View {
    @EnvironmentObject private var store: HompStore
    @Environment(\.hompPalette) private var palette
    @State private var authError: String?

    var body: some View {
        ZStack {
            palette.bgTertiary.ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(palette.accent)
                Text("HompCord заблоковано")
                    .font(.title2.bold())
                    .foregroundStyle(palette.headerPrimary)
                Text("Підтвердіть особу за допомогою Face ID або код-пароля.")
                    .font(.subheadline)
                    .foregroundStyle(palette.textMuted)
                    .multilineTextAlignment(.center)
                if let authError {
                    Text(authError)
                        .font(.caption)
                        .foregroundStyle(palette.danger)
                }
                Button {
                    authenticate()
                } label: {
                    Label("Розблокувати", systemImage: "faceid")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 13)
                        .background(palette.accent, in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            .padding(32)
        }
        .onAppear { authenticate() }
    }

    private func authenticate() {
        let context = LAContext()
        var err: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            authError = err?.localizedDescription ?? "Біометрія недоступна."
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Розблокувати HompCord") { success, error in
            DispatchQueue.main.async {
                if success {
                    store.isAppLocked = false
                    authError = nil
                } else {
                    authError = error?.localizedDescription
                }
            }
        }
    }
}
