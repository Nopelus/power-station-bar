import AppKit
import SwiftUI

@MainActor
final class EcoFlowSignIn: NSObject, BrandSignIn, NSWindowDelegate {
    private let handler: SignInHandler
    private(set) var window: NSWindow?
    /// Grows with every closed window, so that a slow answer to an old one is recognized.
    private var closedWindows = 0

    init(handler: @escaping SignInHandler) { self.handler = handler }

    /// What the person typed goes away together with the window.
    func windowWillClose(_ notification: Notification) {
        window = nil
        closedWindows += 1
    }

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

    /// Whoever closes the window in the middle of a sign-in has changed their mind, so its answer no longer counts.
    func makeHandler() -> SignInHandler {
        let number = closedWindows
        return { [weak self, handler] accountID in
            guard let self, closedWindows == number else { return }
            try await handler(accountID)
            if closedWindows == number { window?.close() }
        }
    }

    private func makeWindow() -> NSWindow {
        let view = EcoFlowSignInView(
            openGuide: { [weak self] in
                self?.window?.close()
                self?.openGuide()
            },
            onAccountID: makeHandler())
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
