import Foundation
import Combine

class LockManager: ObservableObject {
    static let shared = LockManager()

    private let defaultsKey = "lockedBundleIDs"

    @Published var lockedBundleIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(lockedBundleIDs), forKey: defaultsKey)
        }
    }

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        lockedBundleIDs = Set(saved)
    }

    // MARK: - Public API

    func lock(bundleID: String) {
        lockedBundleIDs.insert(bundleID)
    }

    func unlock(bundleID: String) {
        lockedBundleIDs.remove(bundleID)
    }

    func isLocked(_ bundleID: String) -> Bool {
        lockedBundleIDs.contains(bundleID)
    }
}
