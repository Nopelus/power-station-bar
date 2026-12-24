import Foundation

/// The last 24 hours, minute by minute.
public struct History: Sendable {
    /// Power over some time. Remembers how much of the time was covered, so that averages can be combined.
    public struct Average: Codable, Equatable, Sendable {
        /// The time with a known value.
        public private(set) var seconds: TimeInterval = 0
        /// Watt-seconds.
        private var total = 0.0

        public init() {}

        /// Nil when nothing was reported.
        public var mean: Double? { seconds > 0 ? total / seconds : nil }
        public var wattHours: Double { total / 3600 }

        public mutating func add(_ watts: Double?, for time: TimeInterval) {
            guard let watts else { return }
            seconds += time
            total += watts * time
        }

        static func + (left: Self, right: Self) -> Self {
            var sum = left
            sum.seconds += right.seconds
            sum.total += right.total
            return sum
        }
    }

    public struct Point: Codable, Equatable, Sendable {
        public var time: Date
        /// The latest known charge level.
        public var battery: Double?
        public var input = Average()
        public var output = Average()

        init(time: Date) { self.time = time }

        /// A full minute with constant power.
        public init(time: Date, battery: Double?, input: Double?, output: Double?) {
            (self.time, self.battery) = (time, battery)
            self.input.add(input, for: 60)
            self.output.add(output, for: 60)
        }
    }

    public static let span: TimeInterval = 24 * 3600
    /// How long a reading stays true without a newer one. After that the connection counts as lost.
    public static let longestSilence: TimeInterval = 90

    public private(set) var points: [Point]
    /// The newest reading. It counts from its own time until the next one, however unevenly they arrive.
    private var latest: (time: Date, reading: Reading)?

    public init(points: [Point] = []) { self.points = points }

    /// Returns true when a new minute has started, which is the moment to save.
    @discardableResult
    public mutating func add(_ reading: Reading, at now: Date) -> Bool {
        let newest = points.last?.time
        // Some points are "in the future" when the clock was moved back.
        points.removeAll { $0.time > now || now.timeIntervalSince($0.time) > Self.span }
        if let latest { hold(latest.reading, from: latest.time, to: min(now, latest.time + Self.longestSilence)) }
        latest = (now, reading)
        if let battery = reading.battery { update(at: now) { $0.battery = battery } }
        return points.last?.time != newest
    }

    /// Spreads a reading over the minutes it lasted.
    private mutating func hold(_ reading: Reading, from start: Date, to end: Date) {
        guard reading.battery != nil || reading.input != nil || reading.output != nil else { return }
        var time = start
        while time < end {
            let next = min(end, Self.minute(of: time) + 60)
            update(at: time) {
                $0.battery = reading.battery ?? $0.battery
                $0.input.add(reading.input, for: next.timeIntervalSince(time))
                $0.output.add(reading.output, for: next.timeIntervalSince(time))
            }
            time = next
        }
    }

    private mutating func update(at time: Date, _ change: (inout Point) -> Void) {
        let minute = Self.minute(of: time)
        if points.last?.time != minute { points.append(Point(time: minute)) }
        change(&points[points.count - 1])
    }

    private static func minute(of time: Date) -> Date {
        Date(timeIntervalSince1970: (time.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    /// Points since `start`, combined into steps of `minutes`. Gaps stay gaps.
    public func series(since start: Date, step minutes: Int) -> [Point] {
        let width = Double(minutes * 60)
        let groups = Dictionary(grouping: points.filter { $0.time >= start }) {
            ($0.time.timeIntervalSince1970 / width).rounded(.down)
        }
        return groups.sorted { $0.key < $1.key }.map { step, group in
            var point = Point(time: Date(timeIntervalSince1970: step * width))
            point.battery = group.last { $0.battery != nil }?.battery
            point.input = group.reduce(Average()) { $0 + $1.input }
            point.output = group.reduce(Average()) { $0 + $1.output }
            return point
        }
    }

    /// Energy in watt-hours. Time without data counts as zero.
    public func energy(since start: Date) -> (input: Double, output: Double) {
        points.lazy.filter { $0.time >= start }.reduce((0, 0)) { ($0.0 + $1.input.wattHours, $0.1 + $1.output.wattHours) }
    }
}

extension History {
    /// A missing or damaged file gives an empty history: the chart fills up again by itself.
    public init(contentsOf file: URL) {
        let points = try? JSONDecoder().decode([Point].self, from: Data(contentsOf: file))
        self.init(points: points ?? [])
    }

    public func write(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(points).write(to: file, options: .atomic)
    }
}
