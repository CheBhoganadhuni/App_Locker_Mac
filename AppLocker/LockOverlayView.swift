import SwiftUI

struct LockOverlayView: View {
    let appName: String
    var onUnlock: () -> Void

    @State private var errorMessage: String? = nil
    @State private var shakeOffset: CGFloat = 0
    @State private var isAuthenticating = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 64))
                    .foregroundColor(.white)

                Text(appName)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .foregroundColor(.white)

                Text("Locked")
                    .font(.subheadline)
                    .foregroundColor(.gray)

                if let error = errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                        .offset(x: shakeOffset)
                }

                Button(action: requestAuth) {
                    HStack(spacing: 8) {
                        Image(systemName: "touchid")
                        Text("Unlock with Touch ID")
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(isAuthenticating)
            }
        }
    }

    private func requestAuth() {
        isAuthenticating = true
        errorMessage = nil

        AuthManager.shared.authenticate { success, error in
            isAuthenticating = false
            if success {
                onUnlock()
            } else {
                errorMessage = error
                triggerShake()
            }
        }
    }

    private func triggerShake() {
        let amplitude: CGFloat = 8
        withAnimation(.easeOut(duration: 0.06)) { shakeOffset = amplitude }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            withAnimation(.easeInOut(duration: 0.06)) { shakeOffset = -amplitude }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                withAnimation(.easeInOut(duration: 0.06)) { shakeOffset = amplitude * 0.5 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    withAnimation(.easeIn(duration: 0.06)) { shakeOffset = 0 }
                }
            }
        }
    }
}
