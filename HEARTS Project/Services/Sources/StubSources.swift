import CoreLocation
import Foundation

// Extra exposome sources:
//   - Pollen: live data when Open-Meteo has it, otherwise a typical level for the season ("(est.)")
//   - Weather alerts: official heat / cold / air quality alerts from the National Weather Service
// (We tried noise, light at night, and green space from OpenStreetMap, but the free servers
//  were too slow and kept timing out, so we took them out.)


// MARK: - Pollen

/// Tries live pollen from Open-Meteo first. That model mostly covers Europe, so in the US
/// it is usually empty. Then we use a typical Connecticut level for this time of year.
struct PollenSource: ExposomeSource {
    var supportedFactors: [ExposomeFactor] { [.pollen] }

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    func fetch(for factor: ExposomeFactor, at location: CLLocation) async throws -> ExposomeReading? {
        guard factor == .pollen else { return nil }
        if let live = try? await livePollen(at: location) {
            return live
        }
        return seasonalEstimate()
    }

    private func livePollen(at location: CLLocation) async throws -> ExposomeReading? {
        var components = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")!
        components.queryItems = [
            URLQueryItem(name: "latitude",  value: String(format: "%.4f", location.coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", location.coordinate.longitude)),
            URLQueryItem(name: "current",   value: "grass_pollen,birch_pollen,ragweed_pollen"),
            URLQueryItem(name: "timezone",  value: "auto")
        ]
        let (data, _) = try await session.data(from: components.url!)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let current = json?["current"] as? [String: Any] else { return nil }

        // Add up the kinds of pollen that came back (missing ones are null)
        let kinds = ["grass_pollen", "birch_pollen", "ragweed_pollen"]
        let values = kinds.compactMap { current[$0] as? Double }
        guard !values.isEmpty else { return nil }
        let total = values.reduce(0, +)
        return ExposomeReading(
            factor: .pollen,
            numericValue: total,
            displayValue: String(format: "%.0f grains/m³", total),
            timestamp: Date(),
            detail: "Live pollen reading."
        )
    }

    // Typical pollen in Connecticut by month (trees in spring, grass in summer, ragweed in fall)
    private func seasonalEstimate() -> ExposomeReading {
        let month = Calendar.current.component(.month, from: Date())
        let (grains, words): (Double, String)
        switch month {
        case 12, 1, 2: (grains, words) = (0, "Winter: almost no pollen.")
        case 3:        (grains, words) = (30, "Early spring: tree pollen starting.")
        case 4, 5:     (grains, words) = (120, "Spring: tree pollen is high.")
        case 6, 7:     (grains, words) = (50, "Summer: grass pollen.")
        case 8, 9:     (grains, words) = (80, "Late summer: ragweed pollen.")
        case 10:       (grains, words) = (25, "Fall: ragweed is fading.")
        default:       (grains, words) = (5, "Late fall: very little pollen.")
        }
        return ExposomeReading(
            factor: .pollen,
            numericValue: grains,
            displayValue: grains < 20 ? "Low (est.)" : grains < 100 ? "Medium (est.)" : "High (est.)",
            timestamp: Date(),
            detail: words + " Live US pollen data isn't free, so this is the usual level for this time of year."
        )
    }
}


// MARK: - Weather alerts

/// Active warnings for this spot from the National Weather Service (free, no key).
/// Example: "Heat Advisory", "Air Quality Alert", "Winter Storm Warning".
struct WeatherAlertsSource: ExposomeSource {
    var supportedFactors: [ExposomeFactor] { [.weatherAlerts] }

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    func fetch(for factor: ExposomeFactor, at location: CLLocation) async throws -> ExposomeReading? {
        guard factor == .weatherAlerts else { return nil }
        let point = String(format: "%.4f,%.4f", location.coordinate.latitude, location.coordinate.longitude)
        var request = URLRequest(url: URL(string: "https://api.weather.gov/alerts/active?point=\(point)")!)
        request.setValue("HEARTS student app", forHTTPHeaderField: "User-Agent") // weather.gov asks for this
        request.setValue("application/geo+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = json["features"] as? [[String: Any]] else { return nil }

        let events = features.compactMap { ($0["properties"] as? [String: Any])?["event"] as? String }
        let headline = (features.first?["properties"] as? [String: Any])?["headline"] as? String

        return ExposomeReading(
            factor: .weatherAlerts,
            numericValue: Double(events.count),
            displayValue: events.first ?? "None right now",
            timestamp: Date(),
            detail: events.isEmpty ? "No weather or air quality warnings for your area." : events.joined(separator: ", ") + ". " + (headline ?? "")
        )
    }
}
