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
        button.sendAction(on: .leftMouseDown)
    }

    func show(_ state: PanelState) {
        model.state = state
        guard let button = item.button else { return }
        let content = MenuBarContent(state, text: .current)
        // The space keeps the text off the icon.
        button.title = content.title.isEmpty ? "" : " \(content.title)"
        button.toolTip = content.summary
        button.setAccessibilityLabel(AppInfo.name)
        button.setAccessibilityValue(content.summary)
        updateIcon()
    }

    /// A connection takes seconds, so its icon always moves. A search can last for days while the station is away,
    /// so then the icon moves only as long as someone is looking at the panel.
    private var isSweeping: Bool {
        model.state.isWaiting && (model.state.connection == .connecting || popover.isShown)
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func updateIcon() {
        guard isSweeping else {
            sweep?.cancel()
            sweep = nil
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
        let content = MenuBarContent(model.state, text: .current)
        item.button?.image = BatteryIcon.image(
            level: content.level, isCharging: content.isCharging, isLow: content.isLow, sweep: sweep)
        // The moving light would be lost on a dimmed icon.
        item.button?.appearsDisabled = content.isDimmed && sweep == nil
    }

    func open() {
        guard let button = item.button, !popover.isShown else { return }
        onOpen()
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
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
