import SwiftUI

private struct LocalizationKey: EnvironmentKey {
    static let defaultValue = Localization.current
}

extension EnvironmentValues {
    /// Set it with `View.localized(_:)`, so that the system controls inside follow the same language.
    public fileprivate(set) var localization: Localization {
        get { self[LocalizationKey.self] }
        set { self[LocalizationKey.self] = newValue }
    }
}

extension View {
    public func localized(_ localization: Localization) -> some View {
        environment(\.localization, localization).environment(\.locale, localization.locale)
    }
}
