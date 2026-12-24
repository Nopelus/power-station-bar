import StationKit
import StationUI
import Testing

@Suite struct ChannelSelectionTests {
    let short = Channel(notify: "0003", write: "0002")
    let long = Channel(
        notify: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E", write: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")

    @Test func followsTheOrderOfTheDriver() {
        let services = [["6e400003-b5a3-f393-e0a9-e50e24dcca9e", "6e400002-b5a3-f393-e0a9-e50e24dcca9e"], ["0002", "0003"]]
        #expect(Channel.preferred(from: [short, long], in: services) == short)
        #expect(Channel.preferred(from: [long, short], in: services) == long)
    }

    @Test func treatsShortAndFullIdentifiersAlike() {
        let services = [["00000002-0000-1000-8000-00805f9b34fb", "00000003-0000-1000-8000-00805f9b34fb"]]
        #expect(Channel.preferred(from: [short], in: services) == short)
    }

    @Test func needsBothCharacteristicsInOneService() {
        #expect(Channel.preferred(from: [short], in: [["0002"], ["0003"]]) == nil)
        #expect(Channel.preferred(from: [short], in: []) == nil)
    }
}
