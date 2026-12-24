import StationUI
import SwiftUI

/// Sign-in with a password, or with an ID the person already knows.
struct EcoFlowSignInView: View {
    static let brand = "EcoFlow"

    private enum Method { case password, accountID }

    let onAccountID: SignInHandler
    @State private var method = Method.password
    @State private var email = ""
    @State private var password = ""
    @State private var accountID = ""
    @State private var isBusy = false
    @State private var errorMessage: String?
    @Environment(\.localization) private var text

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text(.signInTitle, Self.brand)).font(.title2.bold())
            Text(text(.signInMessage, Self.brand))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker(text(.signInMethod), selection: $method) {
                Text(text(.signInWithPassword)).tag(Method.password)
                Text(text(.signInWithID)).tag(Method.accountID)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            fields
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                if isBusy { ProgressView().controlSize(.small) }
                Button(text(method == .password ? .signIn : .save), action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isComplete || isBusy)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 360)
    }

    @ViewBuilder private var fields: some View {
        switch method {
        case .password:
            TextField(text(.email), text: $email).textContentType(.username)
            SecureField(text(.password), text: $password).textContentType(.password)
        case .accountID:
            TextField(text(.accountID), text: $accountID, prompt: Text(text(.accountIDHint)))
        }
    }

    private var isComplete: Bool {
        switch method {
        case .password: email.contains("@") && !password.isEmpty
        case .accountID: AccountLink.isAccountID(trimmed(accountID))
        }
    }

    private func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func submit() {
        errorMessage = nil
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let id = switch method {
                case .accountID: trimmed(accountID)
                case .password: try await EcoFlowLogin.accountID(email: trimmed(email), password: password)
                }
                password = ""
                try await onAccountID(id)
            } catch {
                errorMessage = message(for: error)
            }
        }
    }

    private func message(for error: any Error) -> String {
        switch error {
        case EcoFlowLogin.Failure.rejected: text(.signInFailed)
        case EcoFlowLogin.Failure.server(let status): text(.signInServerError, Self.brand, status)
        case EcoFlowLogin.Failure.message(let message): text(.signInServerMessage, Self.brand, message)
        case is KeychainError: text(.saveFailed)
        default: error.localizedDescription
        }
    }
}
