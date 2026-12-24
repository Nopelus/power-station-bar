import Foundation

/// The cookie in which EcoFlow's website keeps the signed-in account: `userInfo`, URL-encoded JSON with `user.userId`.
public enum AccountCookie {
    /// The account ID, or nil when this is some other cookie.
    public static func accountID(name: String, domain: String, value: String) -> String? {
        guard name == "userInfo", ".\(domain)".hasSuffix(".ecoflow.com"),
              let json = value.removingPercentEncoding,
              let content = try? JSONDecoder().decode(Content.self, from: Data(json.utf8)) else { return nil }
        return content.user.userId.text
    }

    private struct Content: Decodable { let user: User }
    private struct User: Decodable { let userId: Identifier }

    /// The site writes the ID as a string or as a number.
    private struct Identifier: Decodable {
        let text: String

        init(from decoder: any Decoder) throws {
            let value = try decoder.singleValueContainer()
            text = try (try? value.decode(String.self)) ?? String(value.decode(UInt64.self))
        }
    }
}
