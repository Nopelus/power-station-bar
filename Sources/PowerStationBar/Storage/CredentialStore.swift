import Foundation
import Security

protocol CredentialStore: Sendable {
    /// Nil when nothing is saved for the driver.
    func load(for driverID: String) async throws -> String?
    func save(_ credential: String, for driverID: String) async throws
}

struct KeychainError: Error {
    let status: OSStatus
}

/// Account IDs in the login keychain. Passwords are never stored.
struct Keychain: CredentialStore {
    /// macOS can hold a keychain call until the person answers a prompt: an update of the app has a new signature,
    /// so it has to be allowed again. Hence a thread that may block, neither the main one nor one of Swift's own.
    private static let queue = DispatchQueue(label: "keychain")

    func load(for driverID: String) async throws -> String? {
        try await run {
            var query = item(driverID)
            query[kSecReturnData as String] = true
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
            return String(data: data, encoding: .utf8)
        }
    }

    func save(_ credential: String, for driverID: String) async throws {
        try await run {
            // Never deleted first: if saving fails, the old ID is still there.
            let value = [kSecValueData as String: Data(credential.utf8)]
            var status = SecItemUpdate(item(driverID) as CFDictionary, value as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(item(driverID).merging(value) { $1 } as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw KeychainError(status: status) }
        }
    }

    private func item(_ driverID: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Power Station Bar",
            kSecAttrAccount as String: driverID,
        ]
    }

    private func run<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }
}
