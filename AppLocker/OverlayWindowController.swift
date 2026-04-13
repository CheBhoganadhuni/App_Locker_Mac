import AppKit
import SwiftUI

// MARK: - Shared overlay state (drives all pre-created panels)

class OverlayContent: ObservableObject {
    @Published var appName: String = ""
    @Published var authTrigger: Int = 0     // increment → auto-starts Touch ID
    @Published var isAuthenticating: Bool = false
    @Published var errorMessage: String? = nil
    var onUnlock: (() -> Void)?
}

// MARK: - NSPanel subclass (borderless panels need this to become key)

private class LockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Controller

class OverlayWindowController {
    static let shared = OverlayWindowController()

    /// Shared state observed by every panel's SwiftUI view
    let content = OverlayContent()

    private var panels: [LockPanel] = []

    private init() {
        buildPanels()
        // Rebuild if the user connects / disconnects a monitor
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    /// True while the overlay is on screen — used to ignore system-process activations
    private(set) var isLocked = false

    // MARK: - Public API

    func showOverlay(appName: String, onUnlock: @escaping () -> Void) {
        isLocked = true
        content.appName = appName
        content.onUnlock = onUnlock
        content.errorMessage = nil
        content.authTrigger += 1            // LockOverlayView reacts and auto-starts auth

        panels.forEach {
            $0.alphaValue = 1
            $0.ignoresMouseEvents = false
        }
        panels.first?.makeKeyAndOrderFront(nil)
        panels.dropFirst().forEach { $0.orderFrontRegardless() }
        NSApp.activate(ignoringOtherApps: true)
    }

    func hideOverlay() {
        isLocked = false
        content.isAuthenticating = false
        panels.forEach {
            $0.alphaValue = 0
            $0.ignoresMouseEvents = true
        }
    }

    // MARK: - Panel construction

    @objc private func screensChanged() {
        let wasVisible = panels.first?.alphaValue ?? 0 > 0
        buildPanels()
        if wasVisible {
            panels.forEach { $0.alphaValue = 1; $0.ignoresMouseEvents = false }
            panels.first?.makeKeyAndOrderFront(nil)
        }
    }

    private func buildPanels() {
        panels.forEach { $0.close() }
        panels.removeAll()

        for screen in NSScreen.screens {
            let panel = makePanel(for: screen)
            panels.append(panel)
            panel.orderFrontRegardless()    // positioned but invisible (alpha = 0)
        }
    }

    private func makePanel(for screen: NSScreen) -> LockPanel {
        let panel = LockPanel(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true     // hidden until showOverlay()
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.alphaValue = 0                // invisible until showOverlay()

        let visualEffect = NSVisualEffectView(frame: screen.frame)
        visualEffect.material = .fullScreenUI
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.autoresizingMask = [.width, .height]

        // All panels share the same OverlayContent instance
        let hostingView = NSHostingView(rootView: LockOverlayView(content: content))
        hostingView.frame = screen.frame
        hostingView.autoresizingMask = [.width, .height]

        visualEffect.addSubview(hostingView)
        panel.contentView = visualEffect

        return panel
    }
}
