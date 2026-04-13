import SwiftUI

struct LockOverlayView: View {
    @ObservedObject var content: OverlayContent

    // Local visual state only — shake animation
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

                // Auth status area
                if content.isAuthenticating {
                    // Waiting for finger / password — show spinner, no button
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .scaleEffect(1.3)
                        .padding(.top, 4)
                } else {
                    // Either first load (shouldn't stay long) or retry after failure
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
                }

                // Error message with shake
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
        // Auto-trigger Touch ID every time this overlay is shown (authTrigger increments)
        .onChange(of: content.authTrigger) { _ in
            startAuth()
        }
    }

    private func startAuth() {
        // Shared flag — only one auth in flight across all panels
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
        withAnimation(.easeOut(duration: 0.06))        { shakeOffset =  a }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
        withAnimation(.easeInOut(duration: 0.06))      { shakeOffset = -a }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
        withAnimation(.easeInOut(duration: 0.06))      { shakeOffset =  a * 0.5 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
        withAnimation(.easeIn(duration: 0.06))         { shakeOffset =  0 }
        }}}
    }
}
