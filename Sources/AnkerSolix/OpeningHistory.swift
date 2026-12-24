// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.
import Foundation

/// Remembers which handshake each station accepts, across connections.
///
/// A station that wants the other handshake drops the link without a word, so one connection is
/// not enough to find out. An opening that got no answer makes the next connection try the other.
final class OpeningHistory: @unchecked Sendable {
    private let lock = NSLock()
    private var advertised: [String: Opening] = [:]
    private var learned: [String: Opening] = [:]

    func advertised(_ opening: Opening, by station: String) {
        lock.withLock { advertised[station] = opening }
    }

    /// What a station has answered to counts for more than what it advertises.
    func next(for station: String) -> Opening {
        lock.withLock { learned[station] ?? advertised[station] ?? .plain }
    }

    /// Assumes a refusal until `answered` is called.
    func sent(_ opening: Opening, to station: String) {
        lock.withLock { learned[station] = opening.other }
    }

    func answered(_ opening: Opening, by station: String) {
        lock.withLock { learned[station] = opening }
    }
}
