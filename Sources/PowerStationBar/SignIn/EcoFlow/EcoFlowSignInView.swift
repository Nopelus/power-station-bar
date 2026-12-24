import StationUI
import SwiftUI

/// Sign-in with Apple, with a password, or with an ID the person already knows. Whatever they choose, the app
/// takes the account ID by itself.
struct EcoFlowSignInView: View {
    static let brand = "EcoFlow"

    enum Page { case start, apple, accountID }

    let openGuide: () -> Void
    let onAccountID: SignInHandler
    @State var page = Page.start
    @State private var region = EcoFlowRegion.likely
    @State private var status = WebPageStatus()
    @State private var attempt = 0
    @State private var email = ""
    @State private var password = ""
    @State private var accountID = ""
    @State private var isBusy = false
    @State private var errorMessage: String?
    @Environment(\.localization) private var text

    var body: some View {
        switch page {
        case .start: start
        case .apple: apple
        case .accountID: accountIDForm
        }
    }

    // MARK: Pages

    private var start: some View {
        form(message: .signInMessage) {
            Button { open(.apple) } label: {
                Label(text(.continueWithApple), systemImage: "apple.logo")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                    .background(.primary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            HStack(spacing: 10) {
                VStack { Divider() }
                Text(text(.signInOr)).foregroundStyle(.secondary)
                VStack { Divider() }
            }
            TextField(text(.email), text: $email).textContentType(.username)
            SecureField(text(.password), text: $password).textContentType(.password)
            errorText
            HStack {
                Menu(text(.signInOtherWays)) {
                    Button(text(.signInInBrowser), action: openGuide)
                    Button(text(.signInWithID)) { open(.accountID) }
                }
                .fixedSize()
                Spacer()
                submitButton(.signIn, isReady: email.contains("@") && !password.isEmpty) {
                    try await EcoFlowLogin.accountID(email: trimmed(email), password: password)
                }
            }
        }
    }

    private var accountIDForm: some View {
        form(message: .accountIDMessage) {
            TextField(text(.accountID), text: $accountID, prompt: Text(text(.accountIDHint)))
            errorText
            HStack {
                Button(text(.back)) { open(.start) }
                Spacer()
                submitButton(.save, isReady: AccountLink.isAccountID(trimmed(accountID))) { trimmed(accountID) }
            }
        }
    }

    private var apple: some View {
        VStack(spacing: 0) {
            HStack {
                Button { open(.start) } label: { Label(text(.back), systemImage: "chevron.backward") }
                Spacer()
                if status.isLoading || isBusy { ProgressView().controlSize(.small) }
            }
            .overlay {
                // Before typing a password, people should see whose page it is.
                if !status.host.isEmpty { Label(status.host, systemImage: "lock.fill").foregroundStyle(.secondary) }
            }
            .padding(12)
            Divider()
            EcoFlowWebPage(region: region, crashMessage: text(.pageCrashed), status: $status) { id in submit { id } }
                .id(attempt)
                .overlay {
                    if let error = status.error {
                        VStack(spacing: 12) {
                            Text(error).multilineTextAlignment(.center)
                            Button(text(.tryAgain), action: reload)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .windowBackgroundColor))
                    }
                }
            Divider()
            HStack(spacing: 12) {
                Text(text(.regionHint, Self.brand))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(text(region.other.name)) {
                    region = region.other
                    reload()
                }
                .fixedSize()
            }
            .font(.callout)
            .padding(12)
        }
        .frame(width: 460, height: 700)
        .disabled(isBusy)
    }

    // MARK: Parts

    private func form(message: Phrase, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text(.signInTitle, Self.brand)).font(.title2.bold())
            Text(text(message)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            content()
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 360)
    }

    @ViewBuilder private var errorText: some View {
        if let errorMessage {
            Text(errorMessage).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func submitButton(_ title: Phrase, isReady: Bool, _ accountID: @escaping () async throws -> String) -> some View {
        HStack {
            if isBusy { ProgressView().controlSize(.small) }
            Button(text(title)) { submit(accountID) }
                .keyboardShortcut(.defaultAction)
                .disabled(!isReady || isBusy)
        }
    }

    // MARK: Actions

    private func open(_ page: Page) {
        errorMessage = nil
        status = WebPageStatus()
        self.page = page
    }

    private func reload() {
        status = WebPageStatus()
        attempt += 1
    }

    private func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func submit(_ accountID: @escaping () async throws -> String) {
        errorMessage = nil
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let id = try await accountID()
                password = ""
                try await onAccountID(id)
            } catch {
                if page == .apple { page = .start }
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
