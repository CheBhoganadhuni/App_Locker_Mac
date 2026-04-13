import AppKit
import SwiftUI

class OverlayWindowController {
    static let shared = OverlayWindowController()

    private var panels: [NSPanel] = []

    private init() {}

    // MARK: - Public API

    func showOverlay(appName: String, onUnlock: @escaping () -> Void) {
        hideOverlay()

        for screen in NSScreen.screens {
            let panel = makePanel(for: screen, appName: appName, onUnlock: onUnlock)
            panels.append(panel)
        }

        // Make the first panel key so it captures all keyboard/mouse input
        panels.first?.makeKeyAndOrderFront(nil)
        panels.dropFirst().forEach { $0.orderFrontRegardless() }
        NSApp.activate(ignoringOtherApps: true)
    }

    func hideOverlay() {
        panels.forEach { $0.close() }
        panels.removeAll()
    }

    // MARK: - Panel Construction

    private func makePanel(
        for screen: NSScreen,
        appName: String,
        onUnlock: @escaping () -> Void
    ) -> NSPanel {
        let panel = NSPanel(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false

        // Blur background
        let visualEffect = NSVisualEffectView(frame: screen.frame)
        visualEffect.material = .fullScreenUI
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.autoresizingMask = [.width, .height]

        // SwiftUI overlay content
        let overlayView = LockOverlayView(appName: appName, onUnlock: onUnlock)
        let hostingView = NSHostingView(rootView: overlayView)
        hostingView.frame = screen.frame
        hostingView.autoresizingMask = [.width, .height]

        visualEffect.addSubview(hostingView)
        panel.contentView = visualEffect

        return panel
    }
}
