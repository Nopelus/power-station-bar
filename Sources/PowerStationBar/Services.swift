import Foundation

/// Everything that connects the app to the outside world, so that the demo can replace it.
@MainActor
struct Services {
    let brands: [Brand]
    let radio: any Radio
    let credentials: any CredentialStore
    let settings: Settings
    let history: HistoryStore
    let notifier: any Notifier

    static func real() -> Services {
        Services(
            brands: Brand.all, radio: CentralRadio(), credentials: Keychain(), settings: Settings(defaults: .standard),
            history: HistoryStore(folder: .applicationSupportDirectory.appending(path: "Power Station Bar/History")),
            notifier: SystemNotifier())
    }
}
