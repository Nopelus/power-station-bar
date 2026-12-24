import AppKit
import SwiftUI

@MainActor
final class EcoFlowSignIn: NSObject, BrandSignIn, NSWindowDelegate {
    private let handler: SignInHandler
    private var window: NSWindow?

    init(handler: @escaping SignInHandler) { self.handler = handler }

    /// What the person typed goes away together with the window.
    func windowWillClose(_ notification: Notification) { window = nil }

    /// The web page needs a taller window, which grows downwards. On a small display it would leave the screen.
    func windowDidResize(_ notification: Notification) {
        guard let window, let screen = window.screen?.visibleFrame, window.frame.minY < screen.minY else { return }
        window.setFrameOrigin(NSPoint(x: window.frame.minX, y: screen.minY))
    }

    /// For those who would rather not type an Apple password in an app. The ID comes back as an `AccountLink`.
    private func openGuide() {
        // Opened as a plain file, the page could land in an editor. So ask for the app that handles web links.
        guard let page = Bundle.main.url(forResource: "ecoflow-sign-in", withExtension: "html"),
              let site = URL(string: "https://ecoflow.com"),
              let browser = NSWorkspace.shared.urlForApplication(toOpen: site) else { return }
        NSWorkspace.shared.open([page], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
    }

    func showWindow() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let view = EcoFlowSignInView(
            openGuide: { [weak self] in
                self?.window?.close()
                self?.openGuide()
            },
            onAccountID: { [weak self, handler] accountID in
                try await handler(accountID)
                self?.window?.close()
            })
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = EcoFlowSignInView.brand
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.layoutIfNeeded()
        window.center()
        return window
    }
}
