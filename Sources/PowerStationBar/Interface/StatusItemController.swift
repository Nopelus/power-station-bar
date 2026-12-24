import AppKit
import Observation
import StationUI
import SwiftUI

/// The menu bar item and the panel under it.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    @Observable
    final class Model {
        var state = PanelState()
    }

    private struct Root: View {
        let model: Model
        let perform: (PanelAction) -> Void
        var body: some View { PanelView(state: model.state, perform: perform) }
    }

    var onOpen: () -> Void = {}

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model = Model()
    private var state = PanelState()
    /// What the menu bar shows now.
    private var content: MenuBarContent?
    /// Runs only while the icon moves.
    private var sweep: Task<Void, Never>?

    init(perform: @escaping (PanelAction) -> Void) {
        super.init()
        let content = NSHostingController(rootView: Root(model: model, perform: perform))
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        popover.behavior = .transient
        popover.delegate = self

        guard let button = item.button else { return }
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
        button.target = self
        button.action = #selector(toggle)
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    func show(_ state: PanelState) {
        self.state = state
        // SwiftUI would draw the closed panel too, again and again for every reading.
        if popover.isShown { model.state = state }
        let content = MenuBarContent(state, text: .current)
        guard let button = item.button, content != self.content else { return updateIcon() }
        let hasNewIcon = self.content.map { !content.hasSameIcon(as: $0) } ?? true
        self.content = content
        // The space keeps the text off the icon.
        button.title = content.title.isEmpty ? "" : " \(content.title)"
        button.toolTip = content.summary
        button.setAccessibilityLabel(AppInfo.name)
        button.setAccessibilityValue(content.summary)
        if hasNewIcon, sweep == nil { drawIcon() }
        updateIcon()
    }

    /// A connection takes seconds, so its icon always moves. A search can last for days while the station is away,
    /// so then the icon moves only as long as someone is looking at the panel.
    private var isSweeping: Bool {
        state.isWaiting && (state.connection == .connecting || popover.isShown)
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func updateIcon() {
        guard isSweeping else {
            guard let sweep else { return }
            sweep.cancel()
            self.sweep = nil
            return drawIcon()
        }
        guard sweep == nil else { return }
        sweep = Task { [weak self] in
            let start = ContinuousClock.now
            while !Task.isCancelled {
                let seconds = (ContinuousClock.now - start) / .seconds(1)
                self?.drawIcon(sweep: (seconds / 1.4).truncatingRemainder(dividingBy: 1))
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    private func drawIcon(sweep: Double? = nil) {
        guard let content else { return }
        item.button?.image = BatteryIcon.image(
            level: content.level, isCharging: content.isCharging, isLow: content.isLow, sweep: sweep)
        // The moving light would be lost on a dimmed icon.
        item.button?.appearsDisabled = content.isDimmed && sweep == nil
    }

    func open() {
        guard let button = item.button, !popover.isShown else { return }
        onOpen()
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        model.state = state
        // The panel may need another size than last time.
        popover.contentViewController?.view.layoutSubtreeIfNeeded()
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Without this the keyboard would keep going to the app behind.
        popover.contentViewController?.view.window?.makeKey()
        updateIcon()
    }

    /// Right after launch the item is not in the menu bar yet, and a popover does not open without it.
    func openWhenVisible() async {
        guard let window = item.button?.window else { return }
        if !window.occlusionState.contains(.visible) {
            let changes = NotificationCenter.default
                .notifications(named: NSWindow.didChangeOcclusionStateNotification, object: window).map { _ in }
            for await _ in changes where window.occlusionState.contains(.visible) { break }
        }
        open()
    }

    func popoverDidClose(_ notification: Notification) { updateIcon() }

    func close() { popover.performClose(nil) }

    @objc private func toggle() {
        if popover.isShown { close() } else { open() }
    }
}
