import SwiftUI

/// The charge level, the time left and a bar.
struct ChargeView: View {
    let state: PanelState
    /// Grows with every new connection. The bar lights up once for each.
    @State private var connections = 0
    @Environment(\.localization) private var text
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The time left matters more than the words of the warning, so in a long language only its sign stays.
            ViewThatFits(in: .horizontal) {
                headline(warning: .titleAndIcon)
                headline(warning: .iconOnly)
            }
            bar
                .keyframeAnimator(initialValue: 0.0, trigger: connections) { bar, glow in
                    bar.shadow(color: (state.isLow ? Color.red : .green).opacity(glow), radius: 7)
                } keyframes: { _ in
                    CubicKeyframe(0.8, duration: 0.35)
                    CubicKeyframe(0, duration: 1.3)
                }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: state.reading?.battery)
        .onChange(of: state.isLive, initial: true) {
            if state.isLive, !reduceMotion { connections += 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text(.charge))
        .accessibilityValue(
            [level, state.isLow ? text(.lowBattery) : nil, state.remaining(text, spelledOut: true)]
                .compactMap { $0 }.joined(separator: ", "))
    }

    private func headline(warning: some LabelStyle) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(level)
                .font(.system(size: 34, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: state.reading?.battery ?? 0))
                .foregroundStyle(state.isLive ? .primary : .secondary)
            if state.isLow {
                Label(text(.lowBattery), systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(warning)
                    .font(.subheadline)
                    .foregroundStyle(Color.warningText)
                    .help(text(.lowBattery))
            }
            Spacer()
            if let remaining = state.remaining(text) {
                Text(remaining)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }

    private var level: String { state.reading?.battery.map(text.percent) ?? text(.noValue) }

    private var bar: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                if let battery = state.reading?.battery {
                    // Never shorter than its height, or the capsule would lose its shape.
                    Capsule()
                        .fill(barStyle)
                        .frame(width: max(geometry.size.height, geometry.size.width * min(battery, 100) / 100))
                }
            }
        }
        .frame(height: 8)
    }

    private var barStyle: AnyShapeStyle {
        guard state.isLive else { return AnyShapeStyle(.secondary) }
        return AnyShapeStyle(state.isLow ? Color.red : .green)
    }
}
