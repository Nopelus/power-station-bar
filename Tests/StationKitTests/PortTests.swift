import StationKit
import Testing

@Test func everyPortHasOneDirection() {
    #expect(Port.allCases.filter(\.isInput) == [.acIn, .solarIn, .carIn, .dcIn, .usbIn])
}
