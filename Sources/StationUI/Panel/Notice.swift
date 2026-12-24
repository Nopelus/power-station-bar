import SwiftUI

/// What is going on when there are no fresh readings, and what the person can do about it.
struct Notice: Equatable {
    var message: String
    var isWaiting = false
    var button: Button?

    struct Button: Equatable {
        let title: String
        let action: PanelAction
    }
}

extension PanelState {
    func notice(_ text: Localization) -> Notice? {
        switch connection {
        case .live, .paused, .choosing:
            return nil
        case .searching where !candidates.isEmpty:
            // The usual station is not here, but some other one is.
            return Notice(
                message: text(.noticeOthersNearby),
                button: .init(title: text(.chooseAnotherButton), action: .chooseAnother))
        case .starting, .searching, .connecting:
            return showsReading ? nil : Notice(message: text(.noticeSearching), isWaiting: true)
        case .confirming:
            return Notice(message: text(.noticeConfirming), isWaiting: true)
        case .readingCredential:
            return Notice(message: text(.noticeReadingCredential), isWaiting: true)
        case .credentialUnavailable:
            return Notice(
                message: text(.noticeCredentialUnavailable), button: .init(title: text(.tryAgain), action: .resume))
        case .needsCredential:
            return Notice(message: text(.noticeSignIn), button: signInButton(text))
        case .wrongAccount:
            return Notice(message: text(.noticeWrongAccount, brand ?? ""), button: signInButton(text))
        case .bluetoothOff:
            return Notice(message: text(.noticeBluetoothOff))
        case .bluetoothDenied:
            return Notice(
                message: text(.noticeBluetoothDenied),
                button: .init(title: text(.openSettings), action: .openBluetoothSettings))
        case .bluetoothUnsupported:
            return Notice(message: text(.noticeBluetoothUnsupported))
        case .retrying(.incompatible):
            return Notice(
                message: text(.noticeIncompatible), button: .init(title: text(.reportResults), action: .reportResults))
        case .retrying:
            return Notice(message: text(.noticeRetrying, brand ?? ""))
        }
    }

    private func signInButton(_ text: Localization) -> Notice.Button? {
        station.map { .init(title: text(.signInButton), action: .signIn(driverID: $0.driverID)) }
    }
}

struct NoticeView: View {
    let notice: Notice
    let perform: (PanelAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if notice.isWaiting {
                    ProgressView().controlSize(.small).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                }
                Text(notice.message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let button = notice.button {
                Button(button.title) { perform(button.action) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
    }
}
