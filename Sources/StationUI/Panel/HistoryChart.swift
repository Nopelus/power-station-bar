import Charts
import StationKit
import SwiftUI

/// Power or charge over the last hour or day. The legend doubles as the readout for the pointer.
public struct HistoryChart: View {
    public enum Metric: CaseIterable, Sendable { case power, charge }

    public enum Span: CaseIterable, Sendable {
        case hour, day

        var duration: TimeInterval { self == .hour ? 3600 : History.span }
        /// Minutes per point.
        var step: Int { self == .hour ? 1 : 10 }
        var tick: TimeInterval { self == .hour ? 15 * 60 : 6 * 3600 }
    }

    private let history: History
    private let now: Date
    @State private var metric: Metric
    @State private var span: Span
    @State private var pointer: Date?
    @Environment(\.localization) private var text

    /// The last three arguments are the starting state, for previews.
    public init(history: History, now: Date, metric: Metric = .power, span: Span = .hour, pointer: Date? = nil) {
        (self.history, self.now) = (history, now)
        _metric = State(initialValue: metric)
        _span = State(initialValue: span)
        _pointer = State(initialValue: pointer)
    }

    public var body: some View {
        let points = history.series(since: start, step: span.step)
        let picked = pointer.flatMap { time in
            points.min { abs($0.time.timeIntervalSince(time)) < abs($1.time.timeIntervalSince(time)) }
        }
        VStack(alignment: .leading, spacing: 8) {
            pickers
            if points.count < 2 {
                Text(text(.chartEmpty))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 110)
            } else {
                chart(points, picked: picked)
                legend(points, picked: picked)
            }
        }
    }

    private var start: Date { now.addingTimeInterval(-span.duration) }

    private var pickers: some View {
        HStack {
            Picker(text(.chartMetric), selection: $metric) {
                Text(text(.chartPower)).tag(Metric.power)
                Text(text(.chartCharge)).tag(Metric.charge)
            }
            .fixedSize()
            Spacer()
            Picker(text(.chartRange), selection: $span) {
                Text(text(.chartHour)).tag(Span.hour)
                Text(text(.chartDay)).tag(Span.day)
            }
            .fixedSize()
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    // MARK: Lines

    private enum Line: String {
        case input, output, charge

        var phrase: Phrase {
            switch self {
            case .input: .powerIn
            case .output: .powerOut
            case .charge: .charge
            }
        }

        var color: Color {
            switch self {
            case .input: .powerIn
            case .output: .powerOut
            case .charge: .green
            }
        }
    }

    private struct Sample: Identifiable {
        let line: Line
        let time: Date
        let value: Double
        /// Grows after every gap, so that time without data is not drawn as a line.
        let run: Int

        var series: String { "\(line.rawValue)\(run)" }
        var id: String { "\(line.rawValue)\(time.timeIntervalSince1970)" }
    }

    private func samples(_ points: [History.Point]) -> [Sample] {
        let gap = Double(span.step) * 180
        var run = 0
        var previous: Date?
        return points.flatMap { point in
            if let previous, point.time.timeIntervalSince(previous) > gap { run += 1 }
            previous = point.time
            let values: [(Line, Double?)] =
                metric == .charge ? [(.charge, point.battery)] : [(.input, point.input.mean), (.output, point.output.mean)]
            return values.compactMap { line, value in
                value.map { Sample(line: line, time: point.time, value: $0, run: run) }
            }
        }
    }

    private func chart(_ points: [History.Point], picked: History.Point?) -> some View {
        let samples = samples(points)
        // At least 50 W, so that a few watts of standby don't look like a mountain.
        let top = metric == .charge ? 100 : max(50, (samples.map(\.value).max() ?? 0) * 1.1)
        return Chart {
            ForEach(samples) { sample in
                let time = PlottableValue.value(text(.chartTime), sample.time)
                let value = PlottableValue.value(text(sample.line.phrase), sample.value)
                if sample.line == .charge {
                    AreaMark(x: time, y: value, series: .value("", sample.series))
                        .foregroundStyle(sample.line.color.opacity(0.15))
                        .accessibilityHidden(true)
                }
                LineMark(x: time, y: value, series: .value("", sample.series))
                    .foregroundStyle(sample.line.color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let picked {
                RuleMark(x: .value(text(.chartTime), picked.time))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXScale(domain: start...now)
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                AxisValueLabel {
                    if let time = value.as(Date.self) { Text(time.formatted(axisStyle)).fixedSize() }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Color(nsColor: .separatorColor))
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(metric == .charge ? text.percent(number) : text.watts(number))
                    }
                }
            }
        }
        .chartOverlay { proxy in pointerTracker(proxy) }
        .frame(height: 110)
        .accessibilityLabel(text(metric == .charge ? .chartCharge : .chartPower))
    }

    private func pointerTracker(_ proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                guard case .active(let location) = phase, let frame = proxy.plotFrame else { pointer = nil; return }
                pointer = proxy.value(atX: location.x - geometry[frame].minX)
            }
        }
    }

    /// Round clock times in the local time zone, without those too close to an edge for a whole label.
    private var ticks: [Date] {
        let offset = Double(TimeZone.current.secondsFromGMT(for: now))
        let first = ((start.timeIntervalSince1970 + offset) / span.tick).rounded(.up) * span.tick - offset
        let margin = span.duration * 0.09
        return stride(from: first, to: now.timeIntervalSince1970, by: span.tick)
            .map { Date(timeIntervalSince1970: $0) }
            .filter { $0.timeIntervalSince(start) > margin && now.timeIntervalSince($0) > margin }
    }

    /// Full times on a 12-hour clock would not fit: "6 PM" says enough for a day and "9:30" for an hour.
    private var axisStyle: Date.FormatStyle {
        guard [.oneToTwelve, .zeroToEleven].contains(text.locale.hourCycle) else { return text.timeStyle }
        let style = Date.FormatStyle(locale: text.locale)
        return span == .day ? style.hour() : style.hour(.conversationalDefaultDigits(amPM: .omitted)).minute()
    }

    // MARK: Legend

    /// Exact values under the pointer. Otherwise the energy of the whole period, or the latest charge.
    private func legend(_ points: [History.Point], picked: History.Point?) -> some View {
        let energy = history.energy(since: start)
        return HStack(spacing: 14) {
            if metric == .charge {
                item(.charge, (picked ?? points.last { $0.battery != nil })?.battery.map { text.percent($0) } ?? text(.noValue))
            } else {
                item(.input, picked.map { power($0.input) } ?? text.energy(energy.input))
                item(.output, picked.map { power($0.output) } ?? text.energy(energy.output))
            }
            Spacer(minLength: 0)
            if let picked { Text(text.time(picked.time)).foregroundStyle(.secondary) }
        }
        .font(.subheadline)
        .monospacedDigit()
        .lineLimit(1)
    }

    private func power(_ average: History.Average) -> String { average.mean.map { text.watts($0) } ?? text(.noValue) }

    private func item(_ line: Line, _ value: String) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(line.color).frame(width: 10, height: 3).accessibilityHidden(true)
            Text(text(line.phrase)).foregroundStyle(.secondary)
            Text(value)
        }
        .accessibilityElement(children: .combine)
    }
}
