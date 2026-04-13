import AppKit
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        setupWorkspaceMonitoring()

        // ── Hardcoded test locked app ──────────────────────────────────────
        LockManager.shared.lock(bundleID: "net.whatsapp.WhatsApp")
        print("[AppLocker] Locked apps: \(LockManager.shared.lockedBundleIDs)")
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "AppLocker")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Settings", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit AppLocker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        statusItem?.menu = menu
    }

    // MARK: - Workspace Monitoring

    private func setupWorkspaceMonitoring() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleAppActivation(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        print("[AppLocker] Workspace monitoring active.")
    }

    @objc private func handleAppActivation(_ notification: Notification) {
        guard
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let bundleID = app.bundleIdentifier
        else { return }

        guard bundleID != Bundle.main.bundleIdentifier else { return }

        if LockManager.shared.isLocked(bundleID) {
            let appName = app.localizedName ?? bundleID
            print("[AppLocker] Showing overlay for \(bundleID)")
            OverlayWindowController.shared.showOverlay(appName: appName) {
                print("[AppLocker] Auth succeeded — hiding overlay")
                OverlayWindowController.shared.hideOverlay()
            }
        }
    }

    // MARK: - Settings Window

    @objc private func openSettings() {
        if settingsWindow == nil {
            let hostingController = NSHostingController(rootView: SettingsView())
            let window = NSWindow(contentViewController: hostingController)
            window.title = "AppLocker Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 500, height: 600))
            window.minSize = NSSize(width: 500, height: 600)
            window.center()
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }

        settingsWindow?.orderFrontRegardless()
    }
}
