import AppKit
import SwiftUI
import Combine

class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    // Tracks which app's overlay is currently visible (nil = no overlay)
    private var currentOverlayBundleID: String?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        setupWorkspaceMonitoring()
        observeLockChanges()

        // ── Hardcoded test locked app ──────────────────────────────────────
        LockManager.shared.lock(bundleID: "net.whatsapp.WhatsApp")
        print("[AppLocker] Locked apps: \(LockManager.shared.lockedBundleIDs)")
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateMenuBarIcon(lockedCount: LockManager.shared.lockedBundleIDs.count)

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Settings", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit AppLocker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem?.menu = menu
    }

    private func updateMenuBarIcon(lockedCount: Int) {
        guard let button = statusItem?.button else { return }
        let symbolName = lockedCount > 0 ? "lock.fill" : "lock"
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "AppLocker")
        button.title = lockedCount > 0 ? " \(lockedCount)" : ""
    }

    // MARK: - Lock Change Observer

    private func observeLockChanges() {
        LockManager.shared.$lockedBundleIDs
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ids in
                self?.updateMenuBarIcon(lockedCount: ids.count)
            }
            .store(in: &cancellables)
    }

    // MARK: - Workspace Monitoring

    private func setupWorkspaceMonitoring() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self,
                       selector: #selector(handleAppActivation(_:)),
                       name: NSWorkspace.didActivateApplicationNotification,
                       object: nil)
        nc.addObserver(self,
                       selector: #selector(handleAppTermination(_:)),
                       name: NSWorkspace.didTerminateApplicationNotification,
                       object: nil)
        print("[AppLocker] Workspace monitoring active.")
    }

    @objc private func handleAppActivation(_ notification: Notification) {
        guard
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let bundleID = app.bundleIdentifier,
            bundleID != Bundle.main.bundleIdentifier
        else { return }

        if LockManager.shared.isLocked(bundleID) {
            // Show (or re-show) overlay for this locked app
            currentOverlayBundleID = bundleID
            let appName = app.localizedName ?? bundleID
            print("[AppLocker] Showing overlay for \(bundleID)")
            OverlayWindowController.shared.showOverlay(appName: appName) { [weak self] in
                print("[AppLocker] Auth succeeded — hiding overlay")
                self?.currentOverlayBundleID = nil
                OverlayWindowController.shared.hideOverlay()
            }
        } else if currentOverlayBundleID != nil {
            // User switched away from the locked app — hide the overlay
            print("[AppLocker] User left locked app — hiding overlay")
            currentOverlayBundleID = nil
            OverlayWindowController.shared.hideOverlay()
        }
    }

    @objc private func handleAppTermination(_ notification: Notification) {
        guard
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let bundleID = app.bundleIdentifier,
            bundleID == currentOverlayBundleID
        else { return }

        print("[AppLocker] Locked app terminated — hiding overlay")
        currentOverlayBundleID = nil
        OverlayWindowController.shared.hideOverlay()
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
