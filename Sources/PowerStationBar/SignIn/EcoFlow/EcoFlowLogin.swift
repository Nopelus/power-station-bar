// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.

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

    /// By default nothing about the request stays on disk.
    static func accountID(
        email: String, password: String, configuration: URLSessionConfiguration = .ephemeral
    ) async throws -> String {
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        var failures: [any Error] = []
        for host in hosts {
            do {
                let request = try request(host: host, email: email, password: password)
                let (data, response) = try await session.data(for: request)
                return try accountID(from: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
            } catch {
                failures.append(error)
            }
        }
        throw failures.max { usefulness($0) < usefulness($1) } ?? Failure.rejected
    }

    private static func accountID(from data: Data, status: Int) throws -> String {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw Failure.server(status: status) }
        if let id = reply.accountID, AccountLink.isAccountID(id) { return id }
        throw reply.message.map(Failure.message) ?? Failure.rejected
    }

    /// Each region gives its own error. The one that knows the account complains about the password, the other
    /// one says that there is no such account, which means nothing while the first cannot be reached.
    private static func usefulness(_ error: any Error) -> Int {
        switch error {
        case Failure.message(let message) where message.localizedCaseInsensitiveContains("password"): 3
        case Failure.message: 1
        case Failure.rejected: 0
        default: 2
        }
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
        private struct Content: Decodable { let user: User? }
        private struct User: Decodable { let userId: Identifier? }
        private enum Key: CodingKey { case data, message }

        let accountID: String?
        let message: String?

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            // An error can come with any kind of data, for example an empty string.
            accountID = (try? values.decode(Content.self, forKey: .data))?.user?.userId?.text
            message = try? values.decode(String.self, forKey: .message)
        }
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
