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

    /// URL of the app being authenticated — used to relaunch it on success after it's killed.
    private var authInProgressAppURL: URL?

    /// Bundle IDs that AppLocker intentionally force-terminated for auth.
    /// Prevents handleAppTermination from cancelling the in-progress auth state
    /// when we ourselves are the ones killing the app.
    private var intentionallyKilledBundleIDs = Set<String>()

    /// Apps we relaunched after successful auth, waiting for their first activation.
    /// Not cleared by intermediate activations (Finder briefly focusing while the app
    /// cold-starts), unlike sessionUnlockedBundleID.
    private var pendingRelaunchBundleIDs = Set<String>()

    /// Bundle ID active in the current unlock session — cleared when the user switches
    /// to a different app, so returning to the locked app later re-prompts Touch ID.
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

        // This is the first activation of a freshly relaunched app after successful auth.
        // Checked before sessionUnlockedBundleID because macOS often briefly activates
        // Finder while the app cold-starts, which would have cleared sessionUnlockedBundleID.
        if pendingRelaunchBundleIDs.contains(bundleID) {
            pendingRelaunchBundleIDs.remove(bundleID)
            sessionUnlockedBundleID = bundleID
            return
        }

        // Same app re-focused during the current unlock session (Stage Manager, split-view).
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
        // Grab the app URL before killing it; bail if unavailable (shouldn't happen).
        guard let appURL = app.bundleURL else {
            app.hide()
            return
        }

        // Kill the app immediately so it can't be accessed via dock click, Stage Manager,
        // or any other path while the Touch ID prompt is open.  hide() first to suppress
        // any brief flash, then forceTerminate() to actually remove it.
        app.hide()
        authInProgressForBundleID = bundleID
        authInProgressAppURL = appURL
        intentionallyKilledBundleIDs.insert(bundleID)
        app.forceTerminate()
        print("[AppLocker] Killed and locking \(bundleID)")

        // Trigger native Touch ID — no custom UI, no overlay.
        AuthManager.shared.authenticate { [weak self] success, _ in
            guard let self else { return }
            guard self.authInProgressForBundleID == bundleID else { return }

            let appURL = self.authInProgressAppURL
            self.authInProgressForBundleID = nil
            self.authInProgressAppURL = nil

            if success {
                print("[AppLocker] Unlocked \(bundleID) — relaunching")
                // Mark as pending relaunch BEFORE opening so the activation event
                // is absorbed even if Finder briefly steals focus during cold-start.
                self.pendingRelaunchBundleIDs.insert(bundleID)
                guard let appURL else { return }
                NSWorkspace.shared.openApplication(
                    at: appURL,
                    configuration: NSWorkspace.OpenConfiguration()
                ) { _, _ in }
            } else {
                print("[AppLocker] Auth failed — \(bundleID) remains terminated")
                // App is already dead; user must click it again to retry.
            }
        }
    }

    @objc private func handleAppTermination(_ notification: Notification) {
        guard
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let bundleID = app.bundleIdentifier
        else { return }

        if sessionUnlockedBundleID == bundleID { sessionUnlockedBundleID = nil }

        // If we intentionally killed this app for auth, don't cancel the in-progress
        // auth state — the Touch ID prompt is still showing and we need to relaunch on success.
        if intentionallyKilledBundleIDs.contains(bundleID) {
            intentionallyKilledBundleIDs.remove(bundleID)
            return
        }

        if authInProgressForBundleID == bundleID {
            authInProgressForBundleID = nil
            authInProgressAppURL = nil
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
