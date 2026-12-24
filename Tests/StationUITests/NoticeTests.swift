import StationKit
@testable import StationUI
import Testing

@Suite struct NoticeTests {
    @Test func offersAnotherStationAfterAWrongAccount() {
        var state = PanelState()
        state.connection = .wrongAccount
        state.station = Station(driverID: "ecoflow", id: "SECRET0001", model: "DELTA 3", support: .verified)
        #expect(state.notice(.english)?.buttons.map(\.action) == [.signIn(driverID: "ecoflow"), .chooseAnother])
    }

    @Test func searchesUntilThereIsSomethingToChoose() {
        var state = PanelState()
        state.connection = .choosing
        #expect(state.status(.english) == "Searching…")
        let station = Station(driverID: "ecoflow", id: "SECRET0001", model: "DELTA 3", support: .verified)
        state.candidates = [Candidate(peripheralID: "", station: station, brand: "EcoFlow")]
        #expect(state.status(.english) == "Choose a station")
    }
}
