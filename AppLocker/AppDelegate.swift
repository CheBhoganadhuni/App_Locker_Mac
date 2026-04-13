import AppKit
import SwiftUI
import Combine

class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Lock State

    /// Bundle ID currently undergoing Touch ID (one prompt at a time).
    private var authInProgressForBundleID: String?

    /// The NSRunningApplication being authenticated — held so we can unhide it on success.
    private var authInProgressApp: NSRunningApplication?

    /// Bundle ID that was just unlocked — cleared the moment ANY other regular app activates.
    /// Exists solely to absorb the immediate macOS/Stage Manager re-activation that fires
    /// right after a successful auth, so we don't instantly re-lock the app we just opened.
    private var sessionUnlockedBundleID: String?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        setupWorkspaceMonitoring()
        observeLockChanges()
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
        // Pre-hide locked apps the moment a Space/Stage Manager switch begins —
        // fires before didActivateApplicationNotification so we beat the compositor.
        nc.addObserver(self, selector: #selector(handleSpaceChange),
                       name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    /// Called when the user switches Space or Stage Manager group.
    /// Pre-emptively hides every locked app that is currently running so there
    /// is no visible frame of content before didActivateApplicationNotification fires.
    @objc private func handleSpaceChange() {
        let locked = LockManager.shared.lockedBundleIDs
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  let bid = app.bundleIdentifier,
                  locked.contains(bid) else { continue }
            // Skip apps that are already session-unlocked or mid-auth.
            if sessionUnlockedBundleID == bid { continue }
            if authInProgressForBundleID == bid { continue }
            app.hide()
        }
    }

    @objc private func handleAppActivation(_ notification: Notification) {
        guard
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let bundleID = app.bundleIdentifier,
            bundleID != Bundle.main.bundleIdentifier
        else { return }

        // Ignore system auth agents (SecurityAgent, biometric daemons) — they use
        // .accessory or .prohibited policy. Letting them through would clear the
        // session flag mid-auth and cause an infinite lock loop.
        guard app.activationPolicy == .regular else { return }

        // A different app just became active → the previous unlock session is over.
        // Next time the user returns to that app it will require auth again.
        if let unlocked = sessionUnlockedBundleID, unlocked != bundleID {
            sessionUnlockedBundleID = nil
        }

        guard LockManager.shared.isLocked(bundleID) else { return }

        // Same app re-activated immediately after unlock (Stage Manager / split-view
        // restoring focus) — let it through without re-prompting.
        if sessionUnlockedBundleID == bundleID { return }

        // Already showing a Touch ID prompt for this app — hide again and wait.
        if authInProgressForBundleID == bundleID {
            app.hide()
            return
        }

        // Another app is mid-auth — hide this one silently; user must switch back
        // after the current prompt resolves.
        if authInProgressForBundleID != nil {
            app.hide()
            return
        }

        // ── Lock ──────────────────────────────────────────────────────────────
        // Hide immediately — prevents any visible frame of app content.
        app.hide()
        authInProgressForBundleID = bundleID
        authInProgressApp = app
        print("[AppLocker] Locking \(bundleID)")

        // Trigger native Touch ID — no custom UI, no overlay.
        AuthManager.shared.authenticate { [weak self] success, _ in
            guard let self else { return }
            guard self.authInProgressForBundleID == bundleID else { return }

            let lockedApp = self.authInProgressApp
            self.authInProgressForBundleID = nil
            self.authInProgressApp = nil

            if success {
                print("[AppLocker] Unlocked \(bundleID)")
                // Set session flag BEFORE unhide so the re-activation this triggers
                // is absorbed and doesn't start another auth cycle.
                self.sessionUnlockedBundleID = bundleID
                // Restore the app: unhide its windows then bring it to front.
                guard let lockedApp, !lockedApp.isTerminated else { return }
                lockedApp.unhide()
                if #available(macOS 14.0, *) {
                    lockedApp.activate()
                } else {
                    lockedApp.activate(options: [])
                }
            } else {
                print("[AppLocker] Auth failed — \(bundleID) stays hidden")
                // App stays hidden; user must switch to it again to retry.
            }
        }
    }

    @objc private func handleAppTermination(_ notification: Notification) {
        guard
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let bundleID = app.bundleIdentifier
        else { return }

        if sessionUnlockedBundleID == bundleID { sessionUnlockedBundleID = nil }
        if authInProgressForBundleID == bundleID {
            authInProgressForBundleID = nil
            authInProgressApp = nil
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
        settingsWindow?.makeKeyAndOrderFront(nil)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
