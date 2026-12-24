import UserNotifications

@MainActor
protocol Notifier {
    /// Asks the person the first time. Returns whether the app may show notifications.
    func requestPermission() async -> Bool
    func show(title: String, message: String)
}

struct SystemNotifier: Notifier {
    func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func show(title: String, message: String) {
        let content = UNMutableNotificationContent()
        (content.title, content.body, content.sound) = (title, message, .default)
        // The same identifier, so that a newer warning replaces the older one.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "lowBattery", content: content, trigger: nil))
    }
}
