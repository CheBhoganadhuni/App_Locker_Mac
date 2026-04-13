import SwiftUI

@main
struct AppLockerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // No windows — menu bar only app (LSUIElement hides Dock icon)
        Settings {
            EmptyView()
        }
    }
}
