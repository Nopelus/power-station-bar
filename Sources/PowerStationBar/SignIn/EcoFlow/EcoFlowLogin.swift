import Foundation
import StationUI

/// The only network request of the app: asks EcoFlow for the account ID. Runs only when the person presses Sign In.
enum EcoFlowLogin {
    enum Failure: Error {
        case rejected
        case server(status: Int)
        /// An explanation from the server.
        case message(String)
    }

    /// Accounts live in one of two regions, and only the right one knows the email.
    private static let hosts = ["api.ecoflow.com", "api-e.ecoflow.com"]

    static func accountID(email: String, password: String) async throws -> String {
        // Nothing about the request stays on disk.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }

        var failure = Failure.rejected
        for host in hosts {
            let (data, response) = try await session.data(for: request(host: host, email: email, password: password))
            guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
                failure = .server(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
                continue
            }
            if let id = reply.data?.user?.userId?.text, AccountLink.isAccountID(id) { return id }
            if let message = reply.message { failure = .message(message) }
        }
        throw failure
    }

    private static func request(host: String, email: String, password: String) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://\(host)/auth/login")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(
            Credentials(email: email, password: Data(password.utf8).base64EncodedString()))
        return request
    }

    private struct Credentials: Encodable {
        let email: String
        /// Base64, as the server expects. The connection itself is encrypted.
        let password: String
        var scene = "IOT_APP"
        var appVersion = "1.0.0"
        var userType = "ECOFLOW"
        var oauth = ["bundleId": "com.ef.EcoFlow"]
    }

    private struct Reply: Decodable {
        struct Content: Decodable { let user: User? }
        struct User: Decodable { let userId: Identifier? }

        let data: Content?
        let message: String?
    }

    /// The server sends the ID as a string or as a number.
    private struct Identifier: Decodable {
        let text: String

        init(from decoder: any Decoder) throws {
            let value = try decoder.singleValueContainer()
            text = try (try? value.decode(String.self)) ?? String(value.decode(UInt64.self))
        }
    }
}
