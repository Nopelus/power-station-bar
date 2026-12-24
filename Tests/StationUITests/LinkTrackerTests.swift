import StationUI
import Testing

@Suite struct LinkTrackerTests {
    @Test func opensAtOnceWhenNothingIsClosing() {
        var links = LinkTracker()
        let isFree = links.open("A")
        #expect(isFree)
        let ending = links.ended("A")
        #expect(ending == .current)
    }

    @Test func waitsForTheOldLinkToEnd() {
        var links = LinkTracker()
        _ = links.open("A")
        links.close()
        let isFree = links.open("A")
        #expect(!isFree)

        let old = links.ended("A")
        #expect(old == .previous(canOpen: true))
        let new = links.ended("A")
        #expect(new == .current)
    }

    @Test func anotherStationNeedsNoWaiting() {
        var links = LinkTracker()
        _ = links.open("A")
        links.close()
        let isFree = links.open("B")
        #expect(isFree)
        let old = links.ended("A")
        #expect(old == .previous(canOpen: false))
    }

    @Test func givesUpWaiting() {
        var links = LinkTracker()
        _ = links.open("A")
        links.close()
        _ = links.open("A")
        let first = links.stopWaiting(for: "A")
        #expect(first)
        // The old link has ended in the meantime, so there is nothing left to open.
        let second = links.stopWaiting(for: "A")
        #expect(!second)
    }

    @Test func nothingIsLeftToCloseAfterALinkEnded() {
        var links = LinkTracker()
        _ = links.open("A")
        _ = links.ended("A")
        links.close()
        let isFree = links.open("A")
        #expect(isFree)
    }

    @Test func ignoresStrangers() {
        var links = LinkTracker()
        let ending = links.ended("A")
        #expect(ending == .previous(canOpen: false))
    }
}
