import CoreLocation
import Foundation

// Exposome factors that don't have a free live feed in the US, so we ESTIMATE them:
//   - Noise and light at night: from nearby roads, street lights, and city land (OpenStreetMap)
//   - Green space: from nearby parks and woods (OpenStreetMap), plus the nearest park
//   - Pollen: live data when Open-Meteo has it, otherwise a typical level for the season
// Every estimate says "(est.)" so patients and the care team know it's not a sensor reading.


// MARK: - OpenStreetMap (Overpass) helper

// The free Overpass servers get busy, so we try a few of them before giving up.
struct OverpassClient {
    private let servers = [
        "https://overpass-api.de/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.private.coffee/api/interpreter"
    ]

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        return URLSession(configuration: config)
    }()

    // Runs a query and gives back the JSON, or nil if every server failed
    func run(_ query: String) async -> [String: Any]? {
        for server in servers {
            var request = URLRequest(url: URL(string: server)!)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.setValue("HEARTS student app", forHTTPHeaderField: "User-Agent")
            var form = URLComponents()
            form.queryItems = [URLQueryItem(name: "data", value: query)]
            request.httpBody = form.percentEncodedQuery?.data(using: .utf8)

            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue // try the next server
            }
            return json
        }
        return nil
    }

    // For "out count;" queries: how many things were found
    func count(_ query: String) async -> Int? {
        guard let json = await run(query),
              let elements = json["elements"] as? [[String: Any]],
              let tags = elements.first?["tags"] as? [String: String],
              let total = tags["total"] else { return nil }
        return Int(total)
    }
}


// MARK: - Noise

/// Estimates traffic noise from how many big roads are within 500 m.
struct AmbientNoiseSource: ExposomeSource {
    var supportedFactors: [ExposomeFactor] { [.ambientNoise] }
    private let overpass = OverpassClient()

    func fetch(for factor: ExposomeFactor, at location: CLLocation) async throws -> ExposomeReading? {
        guard factor == .ambientNoise else { return nil }
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude
        let query = """
        [out:json][timeout:10];
        way["highway"~"motorway|trunk|primary|secondary"](around:500,\(lat),\(lon));
        out count;
        """
        guard let roads = await overpass.count(query) else { return nil }

        let db = estimatedDecibels(roadCount: roads)
        return ExposomeReading(
            factor: .ambientNoise,
            numericValue: db,
            displayValue: String(format: "~%.0f dB (est.)", db),
            timestamp: Date(),
            detail: roads == 0 ? "No big roads close by." : "\(roads) busy road sections within about a quarter mile."
        )
    }

    // More big roads nearby = louder. Numbers are typical daytime levels.
    private func estimatedDecibels(roadCount count: Int) -> Double {
        switch count {
        case 0:       return 38   // quiet / rural
        case 1...2:   return 48   // quiet suburb
        case 3...5:   return 55   // suburb
        case 6...10:  return 62   // city
        default:      return min(72, 62 + Double(count - 10) * 0.5)
        }
    }
}


// MARK: - Light at night

/// Estimates how bright the night sky is (Bortle 1-9) from street lights and
/// city land (shops, offices, factories, houses) within 1 km.
struct LightPollutionSource: ExposomeSource {
    var supportedFactors: [ExposomeFactor] { [.lightPollution] }
    private let overpass = OverpassClient()

    func fetch(for factor: ExposomeFactor, at location: CLLocation) async throws -> ExposomeReading? {
        guard factor == .lightPollution else { return nil }
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude

        let lampsQuery = """
        [out:json][timeout:10];
        (
          node["highway"="street_lamp"](around:1000,\(lat),\(lon));
          way["lit"="yes"](around:1000,\(lat),\(lon));
        );
        out count;
        """
        let cityQuery = """
        [out:json][timeout:10];
        way["landuse"~"commercial|retail|industrial"](around:1000,\(lat),\(lon));
        out count;
        """
        let homesQuery = """
        [out:json][timeout:10];
        way["landuse"="residential"](around:1000,\(lat),\(lon));
        out count;
        """
        async let lamps = overpass.count(lampsQuery)
        async let city = overpass.count(cityQuery)
        async let homes = overpass.count(homesQuery)
        guard let l = await lamps, let c = await city, let h = await homes else { return nil }

        // Simple score: lit streets and city land make the sky brighter
        let score = Double(l) * 0.05 + Double(c) * 1.0 + Double(h) * 0.3
        let bortle: Int
        switch score {
        case ..<1:   bortle = 3
        case ..<4:   bortle = 4
        case ..<10:  bortle = 5
        case ..<20:  bortle = 6
        case ..<40:  bortle = 7
        case ..<80:  bortle = 8
        default:     bortle = 9
        }
        return ExposomeReading(
            factor: .lightPollution,
            numericValue: Double(bortle),
            displayValue: "Bortle \(bortle) (est.)",
            timestamp: Date(),
            detail: bortleWords(bortle)
        )
    }

    private func bortleWords(_ bortle: Int) -> String {
        switch bortle {
        case ...3: return "Dark country sky at night."
        case 4...5: return "Suburban sky. Some glow from lights at night."
        case 6...7: return "Bright suburb or town. Lots of light at night."
        default: return "Bright city sky. Very light at night."
        }
    }
}


// MARK: - Green space

/// Estimates how much green space is within 1 km and finds the closest park.
struct GreenSpaceSource: ExposomeSource {
    var supportedFactors: [ExposomeFactor] { [.greenSpace] }
    private let overpass = OverpassClient()

    func fetch(for factor: ExposomeFactor, at location: CLLocation) async throws -> ExposomeReading? {
        guard factor == .greenSpace else { return nil }
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude

        let countQuery = """
        [out:json][timeout:10];
        (
          way["leisure"~"park|garden|nature_reserve|recreation_ground"](around:1000,\(lat),\(lon));
          way["landuse"~"grass|forest|meadow|village_green"](around:1000,\(lat),\(lon));
          way["natural"~"wood|grassland|scrub|heath"](around:1000,\(lat),\(lon));
        );
        out count;
        """
        let parksQuery = """
        [out:json][timeout:10];
        way["leisure"="park"]["name"](around:3000,\(lat),\(lon));
        out center 30;
        """
        async let countResult = overpass.count(countQuery)
        async let parksResult = overpass.run(parksQuery)
        guard let total = await countResult else { return nil }

        let pct = coveragePercent(featureCount: total)
        var detail = "Not many parks or trees within about half a mile."
        if let nearest = nearestPark(in: await parksResult, from: location) {
            detail = String(format: "Closest park: %@ (%.1f miles away).", nearest.name, nearest.miles)
        }

        return ExposomeReading(
            factor: .greenSpace,
            numericValue: pct,
            displayValue: String(format: "~%.0f%% (est.)", pct),
            timestamp: Date(),
            detail: detail
        )
    }

    private func nearestPark(in json: [String: Any]?, from location: CLLocation) -> (name: String, miles: Double)? {
        guard let elements = json?["elements"] as? [[String: Any]] else { return nil }
        var best: (name: String, miles: Double)?
        for park in elements {
            guard let center = park["center"] as? [String: Double],
                  let lat = center["lat"], let lon = center["lon"],
                  let tags = park["tags"] as? [String: String],
                  let name = tags["name"] else { continue }
            let miles = location.distance(from: CLLocation(latitude: lat, longitude: lon)) / 1609.34
            if best == nil || miles < best!.miles {
                best = (name, miles)
            }
        }
        return best
    }

    // More parks/woods nearby = more green space
    private func coveragePercent(featureCount n: Int) -> Double {
        switch n {
        case 0:       return 0
        case 1...2:   return 10
        case 3...5:   return 25
        case 6...10:  return 45
        case 11...20: return 65
        default:      return min(85, Double(n) * 2.0)
        }
    }
}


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
