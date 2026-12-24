/// How the owner of a station gets the account ID of one brand.
@MainActor
protocol BrandSignIn {
    /// Opens a guide in the default browser. The ID comes back as an `AccountLink`.
    func openInBrowser()
    /// Opens a window for those who cannot use the browser.
    func showWindow()
}

/// Receives the ID typed or fetched in the window. Returns when it is saved, throws when it is not.
typealias SignInHandler = @MainActor (_ accountID: String) async throws -> Void
