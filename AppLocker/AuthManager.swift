import LocalAuthentication

class AuthManager {
    static let shared = AuthManager()

    private var isRunning = false   // prevents concurrent LAContext evaluations

    private init() {}

    func authenticate(completion: @escaping (Bool, String?) -> Void) {
        guard !isRunning else { return }
        isRunning = true

        let context = LAContext()
        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "Unlock this app with Touch ID or your password"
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
