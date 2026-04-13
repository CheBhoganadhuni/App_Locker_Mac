import AppKit
import SwiftUI
import Combine

class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    private var currentOverlayBundleID: String?
    private var sessionUnlockedBundleID: String?

    /// The app we called .hide() on — restored when overlay dismisses
    private var hiddenLockedApp: NSRunningApplication?
    /// Prevents the activation fired by our own hide() call from dismissing the overlay
    private var suppressNextActivation = false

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
        button.image = NSImage(systemSymbolName: lockedCount > 0 ? "lock.fill" : "lock",
                               accessibilityDescription: "AppLocker")
        button.title = lockedCount > 0 ? " \(lockedCount)" : ""
    }

    // MARK: - Lock Change Observer

    private func observeLockChanges() {
        LockManager.shared.$lockedBundleIDs
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ids in self?.updateMenuBarIcon(lockedCount: ids.count) }
            .store(in: &cancellables)
    }

    // MARK: - Workspace Monitoring

    private func setupWorkspaceMonitoring() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(handleAppActivation(_:)),
                       name: NSWorkspace.didActivateApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleAppTermination(_:)),
                       name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        print("[AppLocker] Workspace monitoring active.")
    }

    @objc private func handleAppActivation(_ notification: Notification) {
        guard
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let bundleID = app.bundleIdentifier,
            bundleID != Bundle.main.bundleIdentifier
        else { return }

        // ── Guard 1: skip activations WE caused by calling app.hide() ──────
        if suppressNextActivation {
            suppressNextActivation = false
            return
        }

        // ── Guard 2: while overlay is showing, only a real user-initiated
        //    switch (activationPolicy == .regular) should dismiss it.
        //    System auth dialogs (SecurityAgent, Touch ID) are .accessory/.prohibited
        //    and must NOT dismiss the overlay — that was causing the flash. ──
        if OverlayWindowController.shared.isLocked && app.activationPolicy != .regular {
            return
        }

        // ── If user switched away from previously unlocked app → re-lock it ─
        if let unlocked = sessionUnlockedBundleID, unlocked != bundleID {
            sessionUnlockedBundleID = nil
        }

        // ── If overlay is showing for a different app → user switched away ──
        if let overlayID = currentOverlayBundleID, overlayID != bundleID {
            currentOverlayBundleID = nil
            restoreHiddenApp()
            OverlayWindowController.shared.hideOverlay()
        }

        guard LockManager.shared.isLocked(bundleID) else { return }

        // Already authenticated this visit → let them in without re-prompting
        if sessionUnlockedBundleID == bundleID { return }

        // ── Show lock ──────────────────────────────────────────────────────
        let appName = app.localizedName ?? bundleID
        currentOverlayBundleID = bundleID

        // Hide the app immediately so its content is never on screen.
        // suppressNextActivation prevents the resulting activation of another
        // app from accidentally dismissing our overlay.
        suppressNextActivation = true
        hiddenLockedApp = app
        app.hide()

        print("[AppLocker] Locking \(bundleID)")

        OverlayWindowController.shared.showOverlay(appName: appName) { [weak self] in
            guard let self else { return }
            print("[AppLocker] Auth succeeded — restoring \(bundleID)")
            self.sessionUnlockedBundleID = bundleID
            self.currentOverlayBundleID = nil
            self.restoreHiddenApp()                      // bring app back first
            OverlayWindowController.shared.hideOverlay() // then hide our overlay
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
        hiddenLockedApp = nil
        OverlayWindowController.shared.hideOverlay()
    }

    // MARK: - Helpers

    private func restoreHiddenApp() {
        hiddenLockedApp?.unhide()
        hiddenLockedApp = nil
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
