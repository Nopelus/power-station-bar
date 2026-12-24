import Foundation

/// An account ID that a browser hands over: powerstationbar://<driver>/user?id=<digits>.
/// Any web page can open such a link, so the app has to ask the person before it uses the ID.
public struct AccountLink: Equatable, Sendable {
    public static let scheme = "powerstationbar"

    public let driverID: String
    public let accountID: String

    public init?(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == Self.scheme, parts.path == "/user",
              let host = parts.host, !host.isEmpty,
              let items = parts.queryItems, items.count == 1, items[0].name == "id",
              let id = items[0].value, Self.isAccountID(id)
        else { return nil }
        (driverID, accountID) = (host, id)
    }

    public static func isAccountID(_ text: String) -> Bool {
        (6...20).contains(text.count) && text.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
