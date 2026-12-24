import Foundation

/// One-minute averages for the last 24 hours.
public struct History: Equatable, Sendable {
    public struct Point: Codable, Equatable, Sendable {
        public var time: Date
        public var battery: Double
        /// Average power in watts.
        public var input: Double
        public var output: Double
        public var samples: Int

        public init(time: Date, battery: Double, input: Double, output: Double, samples: Int = 1) {
            (self.time, self.battery, self.input, self.output, self.samples) = (time, battery, input, output, samples)
        }
    }

    public static let span: TimeInterval = 24 * 3600

    public private(set) var points: [Point]

    public init(points: [Point] = []) { self.points = points }

    /// Returns true when a new minute has started, which is the moment to save.
    /// Readings without a charge level are skipped.
    @discardableResult
    public mutating func add(_ reading: Reading, at now: Date) -> Bool {
        guard let battery = reading.battery else { return false }
        let input = reading.input ?? 0, output = reading.output ?? 0
        let minute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60)

        if var point = points.last, point.time == minute {
            let count = Double(point.samples)
            point.input = (point.input * count + input) / (count + 1)
            point.output = (point.output * count + output) / (count + 1)
            point.battery = battery
            point.samples += 1
            points[points.count - 1] = point
            return false
        }
        // The later points are only "in the future" when the clock was moved back.
        points.removeAll { $0.time >= minute || now.timeIntervalSince($0.time) > Self.span }
        points.append(Point(time: minute, battery: battery, input: input, output: output))
        return true
    }

    /// Points since `start`, averaged into steps of `minutes`. Gaps stay gaps.
    public func series(since start: Date, step minutes: Int) -> [Point] {
        let width = Double(minutes * 60)
        let groups = Dictionary(grouping: points.filter { $0.time >= start }) {
            ($0.time.timeIntervalSince1970 / width).rounded(.down)
        }
        return groups.sorted { $0.key < $1.key }.compactMap { step, group in
            guard let last = group.last else { return nil }
            let count = Double(group.count)
            return Point(
                time: Date(timeIntervalSince1970: step * width),
                battery: last.battery,
                input: group.reduce(0) { $0 + $1.input } / count,
                output: group.reduce(0) { $0 + $1.output } / count,
                samples: group.reduce(0) { $0 + $1.samples })
        }
    }

    /// Energy in watt-hours. Minutes without data count as zero.
    public func energy(since start: Date) -> (input: Double, output: Double) {
        points.lazy.filter { $0.time >= start }.reduce((0, 0)) { ($0.0 + $1.input / 60, $0.1 + $1.output / 60) }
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
