import CoreLocation
import Foundation
import Observation

@Observable
@MainActor
final class ExposomeService {
    var statuses: [ExposomeFactor: ExposomeStatus] = Dictionary(
        uniqueKeysWithValues: ExposomeFactor.allCases.map { ($0, .loading) }
    )

    private let noaa: NOAAWeatherSource
    private let airNow    = AirNowSource()
    private let heatIndex: HeatIndexSource
    private let noise     = AmbientNoiseSource()
    private let light     = LightPollutionSource()
    private let green     = GreenSpaceSource()
    private let pollen    = PollenSource()
    private let alerts    = WeatherAlertsSource()

    private var lastFetchKey: String?

    init() {
        noaa = NOAAWeatherSource()
        heatIndex = HeatIndexSource(weatherSource: noaa)
    }

    private var allSources: [(ExposomeFactor, any ExposomeSource)] {
        [
            (.temperature,    noaa),
            (.humidity,       noaa),
            (.pm25,           airNow),
            (.aqi,            airNow),
            (.heatIndex,      heatIndex),
            (.ambientNoise,   noise),
            (.lightPollution, light),
            (.greenSpace,     green),
            (.pollen,         pollen),
            (.ozone,          airNow),
            (.weatherAlerts,  alerts)
        ]
    }

    func refresh(location: CLLocation) async {
        let key = String(format: "%.2f,%.2f",
                         location.coordinate.latitude,
                         location.coordinate.longitude)
        guard key != lastFetchKey else { return }
        lastFetchKey = key

        // Reset to loading
        for factor in ExposomeFactor.allCases {
            statuses[factor] = .loading
        }

        // Capture snapshot before resetting, so error paths can reference the last-known value.
        let previousStatuses = statuses

        await withTaskGroup(of: (ExposomeFactor, ExposomeStatus).self) { group in
            for (factor, source) in allSources {
                group.addTask {
                    do {
                        if let reading = try await source.fetch(for: factor, at: location) {
                            return (factor, .available(reading))
                        } else {
                            return (factor, .notAvailable)
                        }
                    } catch {
                        let lastKnown: ExposomeReading?
                        if case .available(let r) = previousStatuses[factor] { lastKnown = r }
                        else { lastKnown = nil }
                        return (factor, .failed(error.localizedDescription, lastKnown: lastKnown))
                    }
                }
            }
            for await (factor, status) in group {
                statuses[factor] = status
            }
        }
    }

    // Today's readings in the format our RAG agent wants (skips anything that didn't load)
    var agentEnvironment: [String: Double] {
        let keys: [(ExposomeFactor, String)] = [
            (.aqi,         "aqi"),
            (.pm25,        "pm25"),
            (.temperature, "temperatureF"),
            (.humidity,    "humidityPercent"),
            (.heatIndex,   "heatIndexF"),
            (.pollen,      "pollen"),
            (.ozone,       "ozone"),
            (.ambientNoise, "noiseDb"),
            (.greenSpace,  "greenSpacePercent"),
            (.lightPollution, "lightBortle"),
            (.weatherAlerts, "activeWeatherAlerts")
        ]
        var env: [String: Double] = [:]
        for (factor, key) in keys {
            if case .available(let reading) = statuses[factor] {
                env[key] = reading.numericValue
            }
        }

        // National Weather Service alerts, as yes(1)/no(0) so the agent can use the right guideline.
        // The Yale doctor asked us to use NWS heat alerts instead of only our own heat numbers.
        if case .available(let alerts) = statuses[.weatherAlerts] {
            let names = (alerts.displayValue + " " + (alerts.detail ?? "")).lowercased()
            env["heatAlert"] = names.contains("heat") ? 1 : 0
            env["coldAlert"] = (names.contains("cold") || names.contains("wind chill") || names.contains("winter") || names.contains("freeze")) ? 1 : 0
            env["airAlert"] = names.contains("air quality") ? 1 : 0
        }
        return env
    }

    func forceRefresh(location: CLLocation) async {
        lastFetchKey = nil
        await refresh(location: location)
    }
}
