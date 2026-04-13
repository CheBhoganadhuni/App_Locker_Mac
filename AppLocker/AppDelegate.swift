import AppKit
import SwiftUI
import Combine

class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    // Which app's overlay is currently on screen
    private var currentOverlayBundleID: String?
    // Which app the user has already authenticated for this visit
    // (cleared when they switch away, so it re-locks on return)
    private var sessionUnlockedBundleID: String?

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

        // If user switched away from the app they previously unlocked → re-lock it
        if let unlocked = sessionUnlockedBundleID, unlocked != bundleID {
            print("[AppLocker] Left \(unlocked) — re-locking for next visit")
            sessionUnlockedBundleID = nil
        }

        // If overlay is showing for a different app → hide it
        if let overlayID = currentOverlayBundleID, overlayID != bundleID {
            currentOverlayBundleID = nil
            OverlayWindowController.shared.hideOverlay()
        }

        guard LockManager.shared.isLocked(bundleID) else { return }

        // Already authenticated for this visit — let them in without re-showing
        if sessionUnlockedBundleID == bundleID {
            return
        }

        // Show overlay
        let appName = app.localizedName ?? bundleID
        currentOverlayBundleID = bundleID
        print("[AppLocker] Showing overlay for \(bundleID)")

        OverlayWindowController.shared.showOverlay(appName: appName) { [weak self] in
            guard let self else { return }
            print("[AppLocker] Auth succeeded — unlocking \(bundleID) for this visit")
            self.sessionUnlockedBundleID = bundleID   // don't re-show until they leave
            self.currentOverlayBundleID = nil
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
        sessionUnlockedBundleID = nil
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
