import StationKit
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

    @Test(arguments: [
        (20.0, 0.0, Reading.Activity.discharging, true), (21, 0, .discharging, false), (10, 100, .charging, false),
        // A little sun does not help when the outlets take ten times more.
        (5, 50, .discharging, true),
    ])
    func warnsOnlyWhenLowAndNotCharging(battery: Double, input: Double, activity: Reading.Activity, isLow: Bool) {
        let content = MenuBarContent(liveState(battery: battery, input: input, output: 500, activity: activity), text: .english)
        #expect(content.isLow == isLow)
        #expect(content.isCharging == (activity == .charging))
    }

    @Test(arguments: [
        (ConnectionState.starting, true), (.searching, true), (.choosing, true), (.connecting, true), (.confirming, true),
        (.live, false), (.bluetoothOff, false), (.needsCredential, false), (.retrying(.noResponse), false),
    ])
    func waitsOnlyWhileTheAppIsBusy(connection: ConnectionState, isWaiting: Bool) {
        var state = PanelState()
        state.connection = connection
        #expect(state.isWaiting == isWaiting)
    }

    @Test func stopsWaitingWhenThereIsSomethingToChoose() {
        var state = PanelState()
        (state.connection, state.candidates) = (.choosing, [Candidate(peripheralID: "", station: liveState().station!, brand: "EcoFlow")])
        #expect(!state.isWaiting)
    }

    @Test func drawsTheIconAgainOnlyWhenItLooksDifferent() {
        let content = MenuBarContent(liveState(battery: 63.4), text: .english)
        #expect(content.hasSameIcon(as: MenuBarContent(liveState(battery: 63.1, input: 900), text: .english)))
        #expect(!content.hasSameIcon(as: MenuBarContent(liveState(battery: 62), text: .english)))
        #expect(!content.hasSameIcon(as: MenuBarContent(liveState(activity: .discharging), text: .english)))
    }

    @Test func speaksInFull() {
        var state = liveState()
        state.reading?.minutesToFull = 85
        #expect(MenuBarContent(state, text: .english).summary == "DELTA 3, 63%, Charging, 1 hour, 25 minutes to full")
    }
}
