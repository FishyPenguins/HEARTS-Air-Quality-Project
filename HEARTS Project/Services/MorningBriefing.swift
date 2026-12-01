import CoreLocation
import Foundation
import UserNotifications

// The daily morning risk notification.
//
// A notification's words have to be written when it is scheduled, not when it shows up.
// So every time the app updates, we look at the FORECAST for the next morning
// (air quality + temperature from Open-Meteo), ask the digital twin what the risk will be,
// and schedule tomorrow's notification with that message, like:
//
//   🟠 Take it easy today
//   Air is unhealthy for you (AQI 128) and it will feel like 91°F.
//   Keep walks short and stay in AC this afternoon.
//
// If the app isn't opened for a few days, backup notifications still remind them to check.
enum MorningBriefing {

    // Called by PatientStore after each update
    static func update(location: CLLocation?, patientId: String) async {
        let defaults = UserDefaults.standard
        let center = UNUserNotificationCenter.current()

        // Clear the old ones first
        let ids = ["morning"] + (1...6).map { "morning-backup-\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)

        guard defaults.bool(forKey: "notificationsOn"),
              defaults.object(forKey: "morningReminder") as? Bool ?? true else { return }

        let hour = defaults.object(forKey: "reminderHour") as? Int ?? 8
        let minute = defaults.object(forKey: "reminderMinute") as? Int ?? 0
        let nextMorning = nextTime(hour: hour, minute: minute)

        // 1. The real one, written from the forecast
        var title = "Good morning from HEARTS"
        var body = "Open HEARTS to see today's air, heat, and heart risk."
        if let location, let forecast = try? await fetchForecast(for: nextMorning, at: location) {
            let risk = try? await TwinClient().whatIf(for: patientId, aqi: forecast.aqi,
                                                      heatIndexF: forecast.feelsLikeHigh, lowF: forecast.low)
            let message = writeMessage(level: risk?.level ?? "low", forecast: forecast)
            title = message.title
            body = message.body
        }
        schedule(id: "morning", title: title, body: body, at: nextMorning)

        // 2. Backups for the next days, in case the app isn't opened (they get replaced when it is)
        for day in 1...6 {
            guard let date = Calendar.current.date(byAdding: .day, value: day, to: nextMorning) else { continue }
            schedule(id: "morning-backup-\(day)", title: "Good morning from HEARTS",
                     body: "Check today's air and heat before you head out, and weigh yourself before breakfast.",
                     at: date)
        }
    }

    // MARK: - The words

    struct Message {
        let title: String
        let body: String
    }

    // Short title with the level, one line on why, one thing to do
    static func writeMessage(level: String, forecast: Forecast) -> Message {
        let title: String
        switch level {
        case "high": title = "🔴 Be careful today"
        case "medium": title = "🟠 Take it easy today"
        default: title = "🟢 Today looks good"
        }

        let aqi = Int(forecast.aqi.rounded())
        let feels = Int(forecast.feelsLikeHigh.rounded())
        let low = Int(forecast.low.rounded())

        // Why
        var air: String
        switch forecast.aqi {
        case ..<51: air = "Air is good (AQI \(aqi))"
        case ..<101: air = "Air is okay (AQI \(aqi))"
        case ..<151: air = "Air is unhealthy for you (AQI \(aqi))"
        default: air = "Air is unhealthy (AQI \(aqi))"
        }
        var weather: String
        if forecast.feelsLikeHigh >= 90 {
            weather = "it will feel like \(feels)°F"
        } else if forecast.low <= 32 {
            weather = "it drops to \(low)°F tonight"
        } else {
            weather = "a high of \(feels)°F"
        }
        let why = air + (weather.hasPrefix("a high") ? " with " : " and ") + weather + "."

        // One thing to do
        let badAir = forecast.aqi > 100
        let hot = forecast.feelsLikeHigh >= 90
        let cold = forecast.low <= 32
        var action: String
        if forecast.aqi > 150 {
            action = "Stay inside as much as you can and keep activity light."
        } else if badAir && hot {
            action = "Keep walks short and stay in AC this afternoon."
        } else if badAir {
            action = "Keep walks short and easy, and watch for shortness of breath."
        } else if hot {
            action = "Stay in AC this afternoon and drink water unless your doctor limits it."
        } else if cold {
            action = "Dress warm and skip shoveling or other hard work outside."
        } else if level == "high" {
            action = "Take it easy and call your care team if you feel worse than usual."
        } else {
            action = "A good day for a short walk. Weigh yourself before breakfast."
        }
        return Message(title: title, body: why + " " + action)
    }

    // MARK: - Forecast

    struct Forecast {
        let aqi: Double            // worst AQI during the day (6 AM - 8 PM)
        let feelsLikeHigh: Double  // °F
        let low: Double            // °F
    }

    private struct AirReply: Decodable {
        struct Hourly: Decodable {
            let time: [String]
            let us_aqi: [Double?]
        }
        let hourly: Hourly
    }

    private struct WeatherReply: Decodable {
        struct Daily: Decodable {
            let time: [String]
            let apparent_temperature_max: [Double?]
            let temperature_2m_min: [Double?]
        }
        let daily: Daily
    }

    static func fetchForecast(for date: Date, at location: CLLocation) async throws -> Forecast? {
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude
        let day = localDayString(date)

        let airURL = URL(string: "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=\(lat)&longitude=\(lon)&hourly=us_aqi&forecast_days=3&timezone=auto")!
        let weatherURL = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&daily=apparent_temperature_max,temperature_2m_min&temperature_unit=fahrenheit&forecast_days=3&timezone=auto")!

        let (airData, _) = try await URLSession.shared.data(from: airURL)
        let (weatherData, _) = try await URLSession.shared.data(from: weatherURL)
        let air = try JSONDecoder().decode(AirReply.self, from: airData)
        let weather = try JSONDecoder().decode(WeatherReply.self, from: weatherData)

        // Worst AQI between 6 AM and 8 PM on that day ("2026-12-02T14:00")
        var worstAQI: Double?
        for (index, time) in air.hourly.time.enumerated() where time.hasPrefix(day) {
            let hour = Int(time.suffix(5).prefix(2)) ?? 0
            if hour >= 6 && hour <= 20, let value = air.hourly.us_aqi[index] {
                worstAQI = max(worstAQI ?? 0, value)
            }
        }

        guard let dayIndex = weather.daily.time.firstIndex(of: day),
              let feels = weather.daily.apparent_temperature_max[dayIndex],
              let low = weather.daily.temperature_2m_min[dayIndex],
              let aqi = worstAQI else { return nil }
        return Forecast(aqi: aqi, feelsLikeHigh: feels, low: low)
    }

    // MARK: - Helpers

    // "2026-12-02" in the patient's own time zone (Open-Meteo uses local time with timezone=auto)
    static func localDayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    // The next time the clock hits hour:minute (today if it hasn't happened yet, otherwise tomorrow)
    private static func nextTime(hour: Int, minute: Int) -> Date {
        let calendar = Calendar.current
        let todayAt = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
        return todayAt > Date() ? todayAt : calendar.date(byAdding: .day, value: 1, to: todayAt) ?? todayAt
    }

    private static func schedule(id: String, title: String, body: String, at date: Date) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
