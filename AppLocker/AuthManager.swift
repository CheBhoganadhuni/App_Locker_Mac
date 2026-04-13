import LocalAuthentication

class AuthManager {
    static let shared = AuthManager()

    private var isRunning = false   // prevents concurrent LAContext evaluations

    private init() {}

    func authenticate(completion: @escaping (Bool, String?) -> Void) {
        guard !isRunning else { return }
        isRunning = true

        let context = LAContext()
        // Biometrics only — no password fallback so a shared laptop password can't bypass the lock.
        context.evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            localizedReason: "Unlock with Touch ID"
        ) { [weak self] success, error in
            DispatchQueue.main.async {
                self?.isRunning = false
                if success {
                    completion(true, nil)
                } else {
                    completion(false, error?.localizedDescription ?? "Authentication failed")
                }
            }
        }
    }
}
