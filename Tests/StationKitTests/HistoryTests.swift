import Foundation
import StationKit
import Testing

@Suite struct HistoryTests {
    /// On a ten-minute boundary, so steps are easy to count.
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func reading(_ battery: Double? = 50, input: Double? = 0, output: Double? = 0) -> Reading {
        var reading = Reading()
        (reading.battery, reading.input, reading.output) = (battery, input, output)
        return reading
    }

    /// Ten minutes, a reading every 30 seconds: input averages 150 W, output 60 W.
    private func tenMinutes() -> History {
        var history = History()
        for sample in 0...20 {
            history.add(reading(50 + Double(sample), input: sample % 2 == 0 ? 100 : 200, output: 60), at: start + Double(sample) * 30)
        }
        return history
    }

    @Test func averagesPowerWithinAMinute() {
        let history = tenMinutes()
        #expect(history.points.count == 11)
        #expect(history.points[0] == .init(time: start, battery: 51, input: 150, output: 60))
    }

    @Test func weighsReadingsByTheTimeTheyLast() {
        var history = History()
        // A burst of high readings lasts three seconds, the low one the rest of the minute.
        for second in 0..<3 { history.add(reading(input: 1000), at: start + Double(second)) }
        history.add(reading(input: 0), at: start + 3)
        history.add(reading(input: 0), at: start + 60)
        #expect(history.points[0].input.mean == 50)
        #expect(abs(history.energy(since: start).input - 1000 * 3 / 3600) < 0.001)
    }

    @Test func splitsAReadingBetweenMinutes() {
        var history = History()
        history.add(reading(70, input: 120), at: start + 50)
        history.add(reading(71, input: 0), at: start + 130)
        #expect(history.points.map(\.input.seconds) == [10, 60, 10])
        #expect(history.points.map(\.input.mean) == [120, 120, 120])
        #expect(history.points.map(\.battery) == [70, 70, 71])
    }

    @Test func aReadingDoesNotOutliveTheSilenceLimit() {
        var history = History()
        history.add(reading(input: 100), at: start)
        history.add(reading(input: 100), at: start + 3600)
        #expect(history.energy(since: start).input == 100 * History.longestSilence / 3600)
        #expect(history.points.map(\.time) == [start, start + 60, start + 3600])
    }

    @Test func reportsWhenAMinuteStarts() {
        var history = History()
        let starts = [0, 59, 60].map { history.add(reading(), at: start + $0) }
        #expect(starts == [true, false, true])
    }

    @Test func skipsMissingValues() {
        var history = History()
        history.add(reading(50, input: 100), at: start)
        history.add(reading(nil, input: nil, output: 40), at: start + 30)
        history.add(reading(nil, input: 100), at: start + 60)
        #expect(history.points[0].input.mean == 100)
        #expect(history.points[0].input.seconds == 30)
        #expect(history.points[0].output.mean == 20)
        #expect(history.points[0].battery == 50)
    }

    @Test func ignoresEmptyReadings() {
        var history = History()
        let isNewMinute = history.add(Reading(), at: start)
        #expect(!isNewMinute)
        #expect(history.points.isEmpty)
    }

    @Test func sumsEnergy() {
        let energy = tenMinutes().energy(since: start)
        #expect(abs(energy.input - 25) < 0.001)
        #expect(abs(energy.output - 10) < 0.001)
        #expect(tenMinutes().energy(since: start + 660) == (0, 0))
    }

    @Test func groupsIntoSteps() {
        let series = tenMinutes().series(since: start, step: 5)
        #expect(series.map(\.time) == [start, start + 300, start + 600])
        #expect(series.map(\.input.mean) == [150, 150, nil])
        #expect(series.map(\.battery) == [59, 69, 70])
    }

    @Test func keepsGaps() {
        var history = tenMinutes()
        history.add(reading(), at: start + 1800)
        #expect(history.series(since: start, step: 10).map(\.time) == [start, start + 600, start + 1800])
    }

    @Test func dropsPointsOlderThanADay() {
        var history = tenMinutes()
        history.add(reading(), at: start + History.span + 600)
        #expect(history.points.map(\.time) == [start + 600, start + 660, start + History.span + 600])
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
        #expect(History(contentsOf: file).points.isEmpty)

        try tenMinutes().write(to: file)
        #expect(History(contentsOf: file).points == tenMinutes().points)

        try Data("damaged".utf8).write(to: file)
        #expect(History(contentsOf: file).points.isEmpty)
    }
}
