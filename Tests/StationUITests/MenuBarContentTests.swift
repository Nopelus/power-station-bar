import StationUI
import Testing

@Suite struct MenuBarContentTests {
    private func title(_ state: PanelState, _ text: Localization = .english) -> String {
        MenuBarContent(state, text: text).title
    }

    @Test func showsChargeAndPower() {
        #expect(title(liveState()) == "63% ↓420 ↑39 W")
        #expect(title(liveState(), .russian) == "63% ↓420 ↑39 Вт")
    }

    @Test func leavesOutZeroPower() {
        #expect(title(liveState(input: 0.4)) == "63% ↑39 W")
        #expect(title(liveState(input: 0, output: nil)) == "63%")
        #expect(title(liveState(battery: nil)) == "↓420 ↑39 W")
    }

    @Test func followsTheSetting() {
        var state = liveState()
        state.menuBarStyle = .percent
        #expect(title(state) == "63%")
        state.menuBarStyle = .battery
        #expect(title(state) == "")
    }

    @Test func dimsOldReadingsAndDropsTheirPower() {
        var state = liveState()
        state.connection = .retrying(.connectionLost)
        let content = MenuBarContent(state, text: .english)
        #expect(content.title == "63%")
        #expect(content.isDimmed)
        #expect(!content.isCharging)
    }

    @Test func isEmptyWithoutReadings() {
        let content = MenuBarContent(PanelState(), text: .english)
        #expect(content.title == "")
        #expect(content.level == nil)
        #expect(content.summary == "Starting…")
    }

    @Test(arguments: [(20.0, 0.0, true), (21, 0, false), (10, 100, false)])
    func warnsOnlyWhenLowAndNotCharging(battery: Double, input: Double, isLow: Bool) {
        let state = liveState(battery: battery, input: input, activity: input > 0 ? .charging : .discharging)
        #expect(MenuBarContent(state, text: .english).isLow == isLow)
    }

    @Test func speaksInFull() {
        var state = liveState()
        state.reading?.minutesToFull = 85
        #expect(MenuBarContent(state, text: .english).summary == "DELTA 3, 63%, Charging, 1 hour, 25 minutes to full")
    }
}
