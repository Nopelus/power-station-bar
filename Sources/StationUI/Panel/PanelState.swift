import Foundation
import StationKit

/// Everything the panel and the menu bar show. A plain value, so any state can be rendered without a station.
public struct PanelState: Sendable {
    /// A brand that connects with an account.
    public struct AccountBrand: Identifiable, Sendable {
        public let id: String
        public let name: String
        public init(id: String, name: String) { (self.id, self.name) = (id, name) }
    }

    public var connection = ConnectionState.starting
    public var station: Station?
    public var brand: String?
    public var reading: Reading?
    public var updated: Date?
    public var candidates: [Candidate] = []
    public var canCancelChoosing = false
    public var history = History()
    public var now = Date()

    public var accountBrands: [AccountBrand] = []
    public var menuBarStyle = MenuBarStyle.percentAndPower
    public var launchesAtLogin = false
    public var warnsAboutLowBattery = false

    public init() {}
}

/// What a person can do in the panel.
public enum PanelAction: Equatable, Sendable {
    case signIn(driverID: String)
    case choose(Candidate.ID)
    case chooseAnother
    case cancelChoosing
    case pause
    case resume
    case openBluetoothSettings
    case setMenuBarStyle(MenuBarStyle)
    case setLaunchAtLogin(Bool)
    case setLowBatteryWarning(Bool)
    case reportResults
    case copyDiagnostics
    case about
    case quit
}

extension PanelState {
    public static let lowBattery = 20.0

    public var isLive: Bool { connection == .live }
    public var isCharging: Bool { isLive && reading?.activity == .charging }
    public var isLow: Bool { isLive && !isCharging && (reading?.battery ?? 100) <= Self.lowBattery }

    /// The app is busy and a result is near, or the panel shows a spinner.
    public var isWaiting: Bool {
        switch connection {
        case .starting, .readingCredential, .connecting, .confirming: true
        case .searching, .choosing: candidates.isEmpty
        default: false
        }
    }

    /// Old readings stay on screen while the app reconnects, but not while the person picks another station.
    var showsReading: Bool { reading != nil && connection != .choosing }

    public func status(_ text: Localization) -> String {
        switch connection {
        case .starting: text(.statusStarting)
        case .bluetoothOff: text(.statusBluetoothOff)
        case .bluetoothDenied: text(.statusBluetoothDenied)
        case .bluetoothUnsupported: text(.statusBluetoothUnsupported)
        case .searching: text(.statusSearching)
        case .choosing where candidates.isEmpty: text(.statusSearching)
        case .choosing: text(.statusChoosing)
        case .readingCredential: text(.statusChecking)
        case .credentialUnavailable: text(.statusNoAccess)
        case .needsCredential: text(.statusNeedsSignIn)
        case .connecting: text(.statusConnecting)
        case .confirming: text(.statusConfirming)
        case .paused(let end): text(.statusPaused, text.time(end))
        case .wrongAccount: text(.statusWrongAccount)
        case .retrying(let failure): text(failure.phrase)
        case .live:
            switch reading?.activity {
            case .charging: text(.statusCharging)
            case .discharging: text(.statusDischarging)
            case .idle, nil: text(.statusIdle)
            }
        }
    }

    /// The notification about a low charge. Nil without a station or its charge.
    public func lowBatteryWarning(_ text: Localization) -> (title: String, message: String)? {
        guard let station, let battery = reading?.battery else { return nil }
        let message = [text.percent(battery), remaining(text, spelledOut: true)].compactMap { $0 }.joined(separator: ". ")
        return (text(.lowBatteryTitle, station.model), message)
    }

    /// Time to full or to empty, or the age of the reading when it is old.
    func remaining(_ text: Localization, spelledOut: Bool = false) -> String? {
        guard isLive else { return updated.map { text(.dataFrom, text.moment($0, now: now)) } }
        switch reading?.activity {
        case .charging:
            return text.duration(minutes: reading?.minutesToFull, spelledOut: spelledOut).map { text(.timeToFull, $0) }
        case .discharging:
            return text.duration(minutes: reading?.minutesToEmpty, spelledOut: spelledOut).map { text(.timeLeft, $0) }
        case .idle, nil:
            return nil
        }
    }
}

extension ConnectionFailure {
    var phrase: Phrase {
        switch self {
        case .couldNotConnect: .failureCouldNotConnect
        case .incompatible: .failureIncompatible
        case .noResponse: .failureNoResponse
        case .connectionLost: .failureConnectionLost
        case .refused: .failureRefused
        case .unexpectedData: .failureUnexpectedData
        case .noNewData: .failureNoNewData
        }
    }
}
