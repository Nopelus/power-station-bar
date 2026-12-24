import StationKit
import SwiftUI

/// Total power in one direction and the ports that carry it.
struct PowerTile: View {
    enum Direction { case input, output }

    private let direction: Direction
    private let total: Double?
    private let ports: [(port: StationKit.Port, watts: Double)]
    private let isLive: Bool
    @Environment(\.localization) private var text
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ direction: Direction, reading: Reading, isLive: Bool) {
        self.direction = direction
        self.isLive = isLive
        total = direction == .input ? reading.input : reading.output
        ports = StationKit.Port.allCases.compactMap { port in
            guard port.isInput == (direction == .input), let watts = reading.ports[port], watts.rounded() > 0 else { return nil }
            return (port, watts)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: direction == .input ? "arrow.down" : "arrow.up")
                    .font(.caption.bold())
                    .foregroundStyle(direction == .input ? Color.powerIn : .powerOut)
                    .accessibilityHidden(true)
                Text(text(direction == .input ? .powerIn : .powerOut))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(total.map(text.watts) ?? text(.noValue))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: total ?? 0))
                .foregroundStyle(isLive ? .primary : .secondary)
                .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: total)
            ForEach(ports, id: \.port) { port, watts in
                HStack(spacing: 5) {
                    Image(systemName: port.symbol).frame(width: 14).accessibilityHidden(true)
                    Text(text(port.phrase)).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(text.number(watts)).monospacedDigit().accessibilityLabel(text.watts(watts))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quinary, in: shape)
        .overlay {
            if contrast == .increased { shape.strokeBorder(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }
}

// Foundation has a Port of its own.
extension StationKit.Port {
    var phrase: Phrase {
        switch self {
        case .acIn: .portACIn
        case .solarIn: .portSolarIn
        case .carIn: .portCarIn
        case .dcIn: .portDCIn
        case .usbIn: .portUSBIn
        case .acOut: .portACOut
        case .usbOut: .portUSBOut
        case .dcOut: .portDCOut
        }
    }

    /// Names of SF Symbols.
    var symbol: String {
        switch self {
        case .acIn: "powerplug"
        case .solarIn: "sun.max"
        case .carIn, .dcOut: "car"
        case .dcIn: "powercord"
        case .acOut: "poweroutlet.type.f"
        case .usbIn, .usbOut: "cable.connector"
        }
    }
}
