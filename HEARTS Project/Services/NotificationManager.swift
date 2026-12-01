import Foundation
import UserNotifications

// Sends the patient notifications:
//   - bad air, heat, and weather alerts for where they are (checked every time the app updates)
//   - a daily morning reminder to check HEARTS
// Each kind of warning is only sent once a day so we don't spam people.
// The switches for all of this are in Settings.
@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard

    // Called once when the app starts so notifications also show while the app is open
    func setUp() {
        center.delegate = self
    }

    // Asks iOS for permission (only pops up the first time)
    func askPermission() async -> Bool {
        let notificationCenter = UNUserNotificationCenter.current()
        return (try? await notificationCenter.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: - Morning reminder

    func updateMorningReminder() {
        center.removePendingNotificationRequests(withIdentifiers: ["morning"])
        guard defaults.bool(forKey: "notificationsOn"), defaults.bool(forKey: "morningReminder") else { return }

        let content = UNMutableNotificationContent()
        content.title = "Good morning from HEARTS"
        content.body = "Take a look at today's air and weather, and weigh yourself before breakfast."
        content.sound = .default

        var time = DateComponents()
        time.hour = defaults.object(forKey: "reminderHour") as? Int ?? 8
        time.minute = defaults.object(forKey: "reminderMinute") as? Int ?? 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        center.add(UNNotificationRequest(identifier: "morning", content: content, trigger: trigger))
    }

    // MARK: - Warnings about the exposome

    // Looks at what the app just measured and sends a warning if something is bad
    func checkConditions(environment: [String: Double], riskLevel: String?) {
        guard defaults.bool(forKey: "notificationsOn") else { return }
        let wantsAir = defaults.object(forKey: "notifyAir") as? Bool ?? true
        let wantsHeat = defaults.object(forKey: "notifyHeat") as? Bool ?? true
        let wantsRisk = defaults.object(forKey: "notifyRisk") as? Bool ?? true

        if wantsHeat && environment["heatAlert"] == 1 {
            send(kind: "heatAlert", title: "Heat alert for your area",
                 body: "The National Weather Service has a heat alert where you are. Stay in air conditioning during the hottest part of the day and drink water.")
        }
        if wantsHeat && environment["coldAlert"] == 1 {
            send(kind: "coldAlert", title: "Cold weather alert",
                 body: "There is a cold weather alert for your area. Dress warm and avoid hard work outside, like shoveling.")
        }
        if wantsAir && environment["airAlert"] == 1 {
            send(kind: "airAlert", title: "Air quality alert",
                 body: "The National Weather Service has an air quality alert where you are. Try to stay inside today.")
        }
        if wantsAir, let aqi = environment["aqi"], aqi > 100 {
            send(kind: "air", title: "The air is unhealthy for you today",
                 body: "The air quality index (AQI) is \(Int(aqi)). Keep time outside short and easy. Open HEARTS for tips.")
        }
        if wantsHeat, let feels = environment["heatIndexF"], feels >= 90 {
            send(kind: "heat", title: "It feels like \(Int(feels.rounded()))°F outside",
                 body: "Heat is hard on the heart. Stay cool, rest often, and drink water unless your doctor said to limit it.")
        }
        if wantsRisk && riskLevel == "high" {
            send(kind: "risk", title: "Be careful today",
                 body: "HEARTS thinks today is a high risk day for your heart. Tap to see why.")
        }
    }

    // Lets the patient see what a notification looks like (button in Settings)
    func sendTest() {
        send(kind: "test-\(Date().timeIntervalSince1970)", title: "HEARTS notifications are on",
             body: "This is what a warning looks like. We'll let you know about bad air, heat, and weather alerts.")
    }

    private func send(kind: String, title: String, body: String) {
        // Only one of each kind per day
        let today = Date().formatted(.iso8601.year().month().day())
        if defaults.string(forKey: "notified-" + kind) == today { return }
        defaults.set(today, forKey: "notified-" + kind)

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        center.add(UNNotificationRequest(identifier: kind, content: content, trigger: trigger))

        AlertLog.add(title: title, body: body)
    }

    // Show the banner even when the app is open
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

// The last 20 warnings we sent, so the Alerts tab can show them
struct AlertLogEntry: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let title: String
    let body: String
}

enum AlertLog {
    static func load() -> [AlertLogEntry] {
        guard let data = UserDefaults.standard.data(forKey: "alertLog") else { return [] }
        return (try? JSONDecoder().decode([AlertLogEntry].self, from: data)) ?? []
    }

    static func add(title: String, body: String) {
        var list = load()
        list.insert(AlertLogEntry(date: Date(), title: title, body: body), at: 0)
        if let data = try? JSONEncoder().encode(Array(list.prefix(20))) {
            UserDefaults.standard.set(data, forKey: "alertLog")
        }
    }
}
