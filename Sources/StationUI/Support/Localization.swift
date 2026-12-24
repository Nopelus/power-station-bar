import Foundation

/// Texts, numbers and times in one language.
public struct Localization: Sendable {
    public let bundle: Bundle
    public let locale: Locale

    public init(bundle: Bundle, locale: Locale) { (self.bundle, self.locale) = (bundle, locale) }

    /// The language macOS picked for the app.
    public static let current = Localization(bundle: .main, locale: .current)

    /// `arguments` fill the placeholders of the text. Numbers choose the plural form.
    public func callAsFunction(_ phrase: Phrase, _ arguments: any CVarArg...) -> String {
        let format = bundle.localizedString(forKey: phrase.rawValue, value: nil, table: nil)
        return arguments.isEmpty ? format : String(format: format, locale: locale, arguments: arguments)
    }
}

// MARK: Values

extension Localization {
    /// Power as a whole number: "1,240". What rounds to zero is shown as zero, without a minus.
    public func number(_ value: Double) -> String {
        abs(value.rounded()).formatted(.number.precision(.fractionLength(0)).locale(locale))
    }

    public func watts(_ value: Double) -> String { self(.watts, number(value)) }

    public func percent(_ value: Double) -> String { self(.percent, number(value)) }

    public func energy(_ wattHours: Double) -> String {
        if wattHours.rounded() < 1000 { return self(.wattHours, number(wattHours)) }
        return self(.kilowattHours, (wattHours / 1000).formatted(.number.precision(.fractionLength(1)).locale(locale)))
    }

    /// Nil for values that say nothing: stations send zero or huge numbers when they have no estimate.
    public func duration(minutes: Int?, spelledOut: Bool = false) -> String? {
        guard let minutes, (1..<5999).contains(minutes) else { return nil }
        let style = Duration.UnitsFormatStyle.units(
            allowed: [.hours, .minutes], width: spelledOut ? .wide : .narrow)
        return Duration.seconds(minutes * 60).formatted(style.locale(locale))
    }

    public func time(_ date: Date) -> String { date.formatted(timeStyle) }

    /// The time alone for today, otherwise with the day.
    public func moment(_ date: Date, now: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? time(date) : date.formatted(timeStyle.day().month(.abbreviated))
    }

    public var timeStyle: Date.FormatStyle { Date.FormatStyle(locale: locale).hour().minute() }
}
