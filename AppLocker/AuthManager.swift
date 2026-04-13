import LocalAuthentication

class AuthManager {
    static let shared = AuthManager()

    private init() {}

    func authenticate(completion: @escaping (Bool, String?) -> Void) {
        let context = LAContext()
        let reason = "Unlock this app with Touch ID or your password"

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: reason
        ) { success, error in
            DispatchQueue.main.async {
                if success {
                    completion(true, nil)
                } else {
                    completion(false, error?.localizedDescription ?? "Authentication failed")
                }
            }
        }
    }
}
