import Foundation
import StationKit

/// What the person wants to see next to the clock.
public enum MenuBarStyle: String, CaseIterable, Sendable {
    case battery, percent, percentAndPower

    var phrase: Phrase {
        switch self {
        case .battery: .showBattery
        case .percent: .showPercent
        case .percentAndPower: .showPower
        }
    }
}

/// The menu bar item as plain values.
public struct MenuBarContent: Equatable, Sendable {
    /// For example "63% ↓420 ↑39 W". Empty when only the battery is shown.
    public let title: String
    /// Spoken by VoiceOver and shown as the tooltip.
    public let summary: String
    public let level: Double?
    public let isCharging: Bool
    public let isLow: Bool
    /// The readings are old or missing.
    public let isDimmed: Bool

    public init(_ state: PanelState, text: Localization) {
        level = state.reading?.battery
        isCharging = state.isCharging
        isLow = state.isLow
        isDimmed = !state.isLive
        title = Self.title(state, text: text)
        summary = [
            state.station?.model, level.map(text.percent), state.status(text), state.remaining(text, spelledOut: true),
        ].compactMap { $0 }.joined(separator: ", ")
    }

    /// Power changes all the time, the icon hardly ever.
    public func hasSameIcon(as other: Self) -> Bool {
        level?.rounded() == other.level?.rounded() && isCharging == other.isCharging && isLow == other.isLow
            && isDimmed == other.isDimmed
    }

    private static func title(_ state: PanelState, text: Localization) -> String {
        guard state.menuBarStyle != .battery, let reading = state.reading else { return "" }
        var parts = reading.battery.map { [text.percent($0)] } ?? []
        // Old power values would mislead: only the charge changes slowly enough to keep.
        if state.menuBarStyle == .percentAndPower, state.isLive {
            let flows = [("↓", reading.input), ("↑", reading.output)].compactMap { arrow, watts in
                watts.flatMap { $0.rounded() > 0 ? arrow + text.number($0) : nil }
            }
            if !flows.isEmpty { parts.append(text(.watts, flows.joined(separator: " "))) }
        }
        return parts.joined(separator: " ")
    }
}
