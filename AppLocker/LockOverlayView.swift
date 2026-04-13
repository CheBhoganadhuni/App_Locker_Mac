import SwiftUI

struct LockOverlayView: View {
    @ObservedObject var content: OverlayContent
    @State private var shakeOffset: CGFloat = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 64))
                    .foregroundColor(.white)

                Text(content.appName)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .foregroundColor(.white)

                Text("Locked")
                    .font(.subheadline)
                    .foregroundColor(.gray)

                // Always show the button — no spinner swap.
                // It dims while Touch ID is running and becomes tappable on failure.
                Button(action: startAuth) {
                    HStack(spacing: 8) {
                        Image(systemName: "touchid")
                        Text(content.errorMessage == nil ? "Unlock with Touch ID" : "Try Again")
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(content.isAuthenticating)
                .opacity(content.isAuthenticating ? 0.45 : 1.0)
                .animation(.easeInOut(duration: 0.15), value: content.isAuthenticating)

                if let error = content.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                        .offset(x: shakeOffset)
                }
            }
        }
        .onChange(of: content.authTrigger) { _ in
            startAuth()
        }
    }

    private func startAuth() {
        guard !content.isAuthenticating else { return }
        content.isAuthenticating = true
        content.errorMessage = nil

        AuthManager.shared.authenticate { success, error in
            content.isAuthenticating = false
            if success {
                content.onUnlock?()
            } else {
                content.errorMessage = error
                triggerShake()
            }
        }
    }

    private func triggerShake() {
        let a: CGFloat = 8
        withAnimation(.easeOut(duration: 0.06))    { shakeOffset =  a }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
        withAnimation(.easeInOut(duration: 0.06))  { shakeOffset = -a }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
        withAnimation(.easeInOut(duration: 0.06))  { shakeOffset =  a * 0.5 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
        withAnimation(.easeIn(duration: 0.06))     { shakeOffset =  0 }
        }}}
    }
}
