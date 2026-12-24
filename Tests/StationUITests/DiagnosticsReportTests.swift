import Foundation
import StationUI
import Testing

@Suite struct DiagnosticsReportTests {
    private func report(_ state: PanelState) -> String {
        DiagnosticsReport(
            appVersion: "1.2.3", system: "Version 14.0", station: state.station, state: state.connection,
            reading: state.reading,
            log: [
                .init(time: Date(timeIntervalSince1970: 1_800_000_000), state: .retrying(.refused(code: 7))),
                .init(time: Date(timeIntervalSince1970: 1_800_000_005), state: .live),
            ]
        ).text
    }

    @Test func describesTheConnection() {
        var state = liveState()
        state.reading?.ports = [.acIn: 420]
        #expect(report(state) == """
            Power Station Bar 1.2.3
            macOS Version 14.0
            Model: DELTA 3 (verified)
            Driver: ecoflow
            State: live
            Reports: battery, input, output, activity, acIn
            Recent states (UTC):
              08:00:00 retrying(refused(code: 7))
              08:00:05 live
            """)
    }

    @Test func keepsTheSerialNumberOut() {
        #expect(!report(liveState()).contains("SECRET0001"))
    }

    @Test func worksWithoutAStation() {
        #expect(report(PanelState()).contains("Model: none\nDriver: none\nState: starting\nReports: nothing"))
    }
}
