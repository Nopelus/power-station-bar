import Foundation
import StationKit
import Testing

@Suite struct HistoryTests {
    /// On a ten-minute boundary, so steps are easy to count.
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func reading(_ battery: Double? = 50, input: Double = 0, output: Double = 0) -> Reading {
        var reading = Reading()
        (reading.battery, reading.input, reading.output) = (battery, input, output)
        return reading
    }

    /// Ten minutes, two samples each: input averages 150 W, output 60 W.
    private func tenMinutes() -> History {
        var history = History()
        for sample in 0..<20 {
            history.add(reading(50 + Double(sample), input: sample % 2 == 0 ? 100 : 200, output: 60), at: start + Double(sample) * 30)
        }
        return history
    }

    @Test func averagesPowerWithinAMinute() {
        let history = tenMinutes()
        #expect(history.points.count == 10)
        #expect(history.points[0] == .init(time: start, battery: 51, input: 150, output: 60, samples: 2))
    }

    @Test func reportsWhenAMinuteStarts() {
        var history = History()
        let starts = [0, 59, 60].map { history.add(reading(), at: start + $0) }
        #expect(starts == [true, false, true])
    }

    @Test func skipsReadingsWithoutCharge() {
        var history = History()
        let isNewMinute = history.add(reading(nil, input: 100), at: start)
        #expect(!isNewMinute)
        #expect(history.points.isEmpty)
    }

    @Test func sumsEnergy() {
        let energy = tenMinutes().energy(since: start)
        #expect(abs(energy.input - 25) < 0.001)
        #expect(abs(energy.output - 10) < 0.001)
        #expect(tenMinutes().energy(since: start + 600) == (0, 0))
    }

    @Test func groupsIntoSteps() {
        let series = tenMinutes().series(since: start, step: 5)
        #expect(series.map(\.time) == [start, start + 300])
        #expect(series.map(\.input) == [150, 150])
        #expect(series.map(\.battery) == [59, 69])
    }

    @Test func keepsGaps() {
        var history = tenMinutes()
        history.add(reading(), at: start + 1800)
        #expect(history.series(since: start, step: 10).map(\.time) == [start, start + 1800])
    }

    @Test func dropsPointsOlderThanADay() {
        var history = tenMinutes()
        history.add(reading(), at: start + History.span + 540)
        #expect(history.points.map(\.time) == [start + 540, start + History.span + 540])
    }

    @Test func dropsTheFutureWhenTheClockMovesBack() {
        var history = tenMinutes()
        history.add(reading(), at: start + 120)
        #expect(history.points.map(\.time) == [start, start + 60, start + 120])
    }

    @Test func survivesARoundTripThroughAFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "nested/history.json")
        #expect(History(contentsOf: file) == History())

        try tenMinutes().write(to: file)
        #expect(History(contentsOf: file) == tenMinutes())

        try Data("damaged".utf8).write(to: file)
        #expect(History(contentsOf: file) == History())
    }
}
