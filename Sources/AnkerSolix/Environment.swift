import Foundation

/// Everything a session takes from outside, so that tests can replay a recorded handshake.
struct Environment: Sendable {
    var now: @Sendable () -> Date
    var timeZone: @Sendable () -> TimeZone
    var makePrivateKey: @Sendable () -> [UInt8]

    static let live = Environment(
        now: { Date() },
        timeZone: { .current },
        makePrivateKey: Crypto.makePrivateKey
    )

    /// Unix time as four little-endian bytes.
    var timestamp: [UInt8] {
        UInt32(truncatingIfNeeded: Int64(now().timeIntervalSince1970)).littleEndianBytes
    }

    /// Seconds west of UTC, the way POSIX counts them.
    var secondsWest: [UInt8] {
        Int32(-timeZone().secondsFromGMT(for: now())).littleEndianBytes
    }

    /// The time zone with its daylight saving rule, for example `GMT0BST,M3.5.0/1,M10.5.0`.
    var posixTimeZone: String {
        timeZone().posixRule ?? timeZone().fixedPosixRule(at: now())
    }
}

extension TimeZone {
    /// The last line of the zone's tz database file. Zones made from a bare offset have no file.
    var posixRule: String? {
        let file = (self as NSTimeZone).data
        guard file.starts(with: Data("TZif".utf8)), file.last == UInt8(ascii: "\n"),
              let line = file.split(separator: UInt8(ascii: "\n")).last
        else { return nil }
        return String(bytes: line, encoding: .ascii)
    }

    func fixedPosixRule(at date: Date) -> String {
        let minutesWest = -secondsFromGMT(for: date) / 60
        let sign = minutesWest < 0 ? "-" : ""
        let (hours, minutes) = abs(minutesWest).quotientAndRemainder(dividingBy: 60)
        return "UTC\(sign)\(hours)" + (minutes == 0 ? "" : ":\(minutes)")
    }
}

extension FixedWidthInteger {
    var littleEndianBytes: [UInt8] {
        withUnsafeBytes(of: littleEndian, Array.init)
    }
}
