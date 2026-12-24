import AppKit
import OSLog
import ServiceManagement
import StationKit
import StationUI

/// Ties the parts together: shows what the controller knows and carries out what the person asks for.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let services: Services
    private let controller: StationController
    private let text = Localization.current
    private let logger = Logger(category: "app")
    private var statusItem: StatusItemController?
    private var signIns: [String: any BrandSignIn] = [:]
    /// Asking the system takes a while, so only when the answer may have changed.
    private var launchesAtLogin = false
    private var lowBattery = LowBatteryWatch()
    private var watchedStation: Candidate.ID?

    init(services: Services) {
        self.services = services
        controller = StationController(services)
        super.init()
        for brand in services.brands {
            let driverID = brand.driver.id
            signIns[driverID] = brand.makeSignIn? { [weak self] accountID in
                try await self?.controller.signIn(driverID: driverID, accountID: accountID)
                self?.statusItem?.open()
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu(text)
        let statusItem = StatusItemController { [weak self] in self?.perform($0) }
        self.statusItem = statusItem
        statusItem.onOpen = { [weak self] in self?.checkLaunchAtLogin() }
        controller.onChange = { [weak self] in self?.refresh() }

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)

        let isFirstLaunch = services.settings.station == nil
        controller.start()
        refresh()
        // Nothing else would tell a new person where the app went.
        if isFirstLaunch { Task { await statusItem.openWhenVisible() } }
    }

    func applicationWillTerminate(_ notification: Notification) { services.history.save() }

    /// Opening the app again is how people look for it when the menu bar is full.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        statusItem?.open()
        return false
    }

    @objc private func willSleep() {
        controller.send(.willSleep)
        services.history.save()
    }
    @objc private func didWake() { controller.send(.didWake) }

    // MARK: State

    private func refresh() {
        let machine = controller.machine
        if let current = machine.current {
            services.history.add(machine.reading, of: current.id, at: machine.updated)
        }
        var state = PanelState()
        state.connection = machine.state
        state.station = machine.current?.station
        state.brand = machine.current?.brand
        state.reading = machine.reading
        state.updated = machine.updated
        state.candidates = machine.candidates
        state.canCancelChoosing = machine.canCancelChoosing
        state.history = services.history.history
        state.accountBrands = services.brands.map(\.driver).filter { signIns[$0.id] != nil }.map { .init(id: $0.id, name: $0.brand) }
        state.menuBarStyle = services.settings.menuBarStyle
        state.launchesAtLogin = launchesAtLogin
        state.warnsAboutLowBattery = services.settings.warnsAboutLowBattery
        statusItem?.show(state)
        warnAboutLowBattery(state)
    }

    private func warnAboutLowBattery(_ state: PanelState) {
        let station = controller.machine.current?.id
        if station != watchedStation { (watchedStation, lowBattery) = (station, LowBatteryWatch()) }
        guard state.warnsAboutLowBattery, state.isLive, let reading = state.reading, lowBattery.add(reading),
              let warning = state.lowBatteryWarning(text) else { return }
        services.notifier.show(title: warning.title, message: warning.message)
    }

    private func checkLaunchAtLogin() {
        launchesAtLogin = SMAppService.mainApp.status == .enabled
        refresh()
    }

    // MARK: Actions

    private func perform(_ action: PanelAction) {
        switch action {
        case .signIn(let driverID):
            statusItem?.close()
            signIns[driverID]?.showWindow()
        case .choose(let station): controller.send(.choose(station))
        case .chooseAnother: controller.send(.chooseAnother)
        case .cancelChoosing: controller.send(.cancelChoosing)
        case .pause: controller.send(.pause)
        case .resume: controller.send(.resume)
        case .openBluetoothSettings:
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")
        case .setMenuBarStyle(let style):
            services.settings.menuBarStyle = style
            refresh()
        case .setLaunchAtLogin(let isOn): setLaunchAtLogin(isOn)
        case .setLowBatteryWarning(let isOn): setLowBatteryWarning(isOn)
        case .reportResults: NSWorkspace.shared.open(AppInfo.reports)
        case .copyDiagnostics: copyDiagnostics()
        case .about: showAbout()
        case .quit: NSApp.terminate(nil)
        }
    }

    private func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    private func setLaunchAtLogin(_ isOn: Bool) {
        let service = SMAppService.mainApp
        do {
            if isOn { try service.register() } else { try service.unregister() }
            // The person switched the app off in System Settings before, and only they can switch it on there.
            if isOn, service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            logger.error("launch at login: \(error.localizedDescription, privacy: .public)")
            showError(text(.launchAtLoginFailed), error)
        }
        checkLaunchAtLogin()
    }

    private func setLowBatteryWarning(_ isOn: Bool) {
        guard isOn else {
            services.settings.warnsAboutLowBattery = false
            return refresh()
        }
        Task {
            let isAllowed = await services.notifier.requestPermission()
            services.settings.warnsAboutLowBattery = isAllowed
            // A station that is low already is worth a warning right away.
            lowBattery = LowBatteryWatch()
            refresh()
            // macOS asks only once. After a refusal the switch is in System Settings.
            if !isAllowed { open("x-apple.systempreferences:com.apple.Notifications-Settings.extension") }
        }
    }

    private func copyDiagnostics() {
        let machine = controller.machine
        let report = DiagnosticsReport(
            appVersion: appVersion, system: ProcessInfo.processInfo.operatingSystemVersionString,
            station: machine.current?.station, state: machine.state, reading: machine.reading, log: controller.log)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report.text, forType: .string)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    }

    private func showAbout() {
        statusItem?.close()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ]
        let credits = NSMutableAttributedString(string: text(.aboutNotice) + "\n\n", attributes: attributes)
        credits.append(NSAttributedString(
            string: text(.aboutLink), attributes: attributes.merging([.link: AppInfo.repository]) { $1 }))
        NSApp.activate()
        // An empty build number: it is the same as the version, which the panel shows anyway.
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .version: ""])
    }

    // MARK: Accounts from the browser

    func application(_ app: NSApplication, open urls: [URL]) {
        guard let link = urls.lazy.compactMap(AccountLink.init).first,
              let brand = services.brands.first(where: { $0.driver.id == link.driverID && $0.makeSignIn != nil })
        else { return logger.notice("ignored a link") }

        let alert = NSAlert()
        alert.messageText = text(.linkTitle, brand.driver.brand)
        alert.informativeText = text(.linkMessage, String(link.accountID.suffix(4)))
        alert.addButton(withTitle: text(.linkConfirm))
        alert.addButton(withTitle: text(.cancel))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        Task {
            do {
                try await controller.signIn(driverID: link.driverID, accountID: link.accountID)
                statusItem?.open()
            } catch {
                showError(text(.saveFailed), error)
            }
        }
    }

    private func showError(_ message: String, _ error: any Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        if !(error is KeychainError) { alert.informativeText = error.localizedDescription }
        NSApp.activate()
        alert.runModal()
    }
}
