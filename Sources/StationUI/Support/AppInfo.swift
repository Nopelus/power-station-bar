import Foundation

public enum AppInfo {
    public static let name = "Power Station Bar"
    public static let repository = URL(string: "https://github.com/Nopelus/power-station-bar")!
    /// Opens the list of report forms, or an empty issue when there are none.
    public static let reports = repository.appending(path: "issues/new/choose")
}
