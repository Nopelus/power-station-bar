/// How the owner of a station gets the account ID of one brand.
@MainActor
protocol BrandSignIn {
    func showWindow()
}

/// Receives the ID that the window got. Returns when it is saved, throws when it is not.
typealias SignInHandler = @MainActor (_ accountID: String) async throws -> Void
