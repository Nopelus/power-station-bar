import Foundation
import Testing
@testable import AnkerSolix

@Suite struct EnvironmentTests {
    private func environment(_ zone: TimeZone, at time: TimeInterval = 1_770_827_074) -> Environment {
        Environment(now: { Date(timeIntervalSince1970: time) }, timeZone: { zone }, makePrivateKey: { [] })
    }

    @Test(arguments: [
        ("Europe/London", "GMT0BST,M3.5.0/1,M10.5.0"),
        ("America/New_York", "EST5EDT,M3.2.0,M11.1.0"),
        ("Asia/Kolkata", "IST-5:30"),
    ])
    func usesTheRuleOfTheTimeZone(identifier: String, rule: String) throws {
        #expect(environment(try #require(TimeZone(identifier: identifier))).posixTimeZone == rule)
    }

    @Test(arguments: [(3 * 3600, "UTC-3"), (-19_800, "UTC5:30"), (0, "UTC0")])
    func writesABareOffset(seconds: Int, rule: String) throws {
        let zone = try #require(TimeZone(secondsFromGMT: seconds))
        #expect(zone.fixedPosixRule(at: .now) == rule)
    }

    @Test func aZoneWithoutAFileUsesItsOffset() throws {
        #expect(environment(try #require(TimeZone(secondsFromGMT: 10_800))).posixTimeZone == "UTC-3")
    }

    @Test func countsSecondsWest() throws {
        #expect(environment(try #require(TimeZone(secondsFromGMT: 3600))).secondsWest == [0xf0, 0xf1, 0xff, 0xff])
    }

    @Test func liveKeysDiffer() throws {
        let keys = (Environment.live.makePrivateKey(), Environment.live.makePrivateKey())
        #expect(keys.0 != keys.1)
        #expect(try Crypto.publicKey(for: keys.0).count == 64)
    }
}
