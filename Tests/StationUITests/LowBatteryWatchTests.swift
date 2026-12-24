import StationKit
import StationUI
import Testing

@Suite struct LowBatteryWatchTests {
    /// The charge levels at which a warning comes.
    private func warnings(_ levels: [Double], activity: Reading.Activity? = .discharging) -> [Double] {
        var watch = LowBatteryWatch()
        var warned: [Double] = []
        for level in levels where watch.add(reading(level, activity)) { warned.append(level) }
        return warned
    }

    private func reading(_ battery: Double?, _ activity: Reading.Activity?) -> Reading {
        var reading = Reading()
        (reading.battery, reading.activity) = (battery, activity)
        return reading
    }

    @Test func warnsOnceAtEachLevel() {
        #expect(warnings([30, 21, 20, 19, 15, 10, 9, 3, 0]) == [20, 10])
    }

    @Test func warnsOnceWhenBothLevelsPassAtOnce() {
        #expect(warnings([30, 8, 7]) == [8])
    }

    @Test func aFlickeringValueDoesNotWarnAgain() {
        #expect(warnings([20, 21, 20, 22, 19]) == [20])
    }

    @Test func warnsAgainAfterCharging() {
        #expect(warnings([20, 10, 60, 20, 10]) == [20, 10, 20, 10])
        // Charged a little: only the lower level counts again.
        #expect(warnings([20, 10, 18, 10]) == [20, 10, 10])
    }

    @Test func keepsQuietWhileCharging() {
        var watch = LowBatteryWatch()
        let warned1 = watch.add(reading(12, .charging))
        #expect(!warned1)
        // The power went out before the battery was full enough.
        let warned2 = watch.add(reading(12, .discharging))
        #expect(warned2)
    }

    @Test func needsAChargeButNoActivity() {
        #expect(warnings([15], activity: nil) == [15])
        var watch = LowBatteryWatch()
        let warned3 = watch.add(reading(nil, .discharging))
        #expect(!warned3)
    }

    @Test func tellsWhichStationAndHowLong() throws {
        var state = liveState(battery: 20, activity: .discharging)
        state.reading?.minutesToEmpty = 85
        let warning = try #require(state.lowBatteryWarning(.russian))
        #expect(warning.title == "DELTA 3: низкий заряд")
        #expect(warning.message == "20%. Осталось 1 час 25 минут")
        #expect(PanelState().lowBatteryWarning(.russian) == nil)
    }
}
