import Foundation
import SwiftUI

enum ExposomeFactor: String, CaseIterable, Identifiable {
    case temperature    = "Temperature"
    case humidity       = "Humidity"
    case pm25           = "PM2.5"
    case aqi            = "Air Quality Index"
    case heatIndex      = "Heat Index"
    case pollen         = "Pollen Count"
    case ozone          = "Ozone"
    case weatherAlerts  = "Weather Alerts"

    var id: String { rawValue }

    var unit: String {
        switch self {
        case .temperature:    return "°F"
        case .humidity:       return "%"
        case .pm25:           return "µg/m³"
        case .aqi:            return ""
        case .heatIndex:      return "°F"
        case .pollen:         return "grains/m³"
        case .ozone:          return "µg/m³"
        case .weatherAlerts:  return ""
        }
    }

    var symbolName: String {
        switch self {
        case .temperature:    return "thermometer.medium"
        case .humidity:       return "humidity"
        case .pm25:           return "aqi.medium"
        case .aqi:            return "aqi.high"
        case .heatIndex:      return "sun.max.fill"
        case .pollen:         return "allergens"
        case .ozone:          return "sun.haze.fill"
        case .weatherAlerts:  return "exclamationmark.triangle.fill"
        }
    }

    var sourceName: String {
        switch self {
        case .temperature, .humidity: return "Open-Meteo"
        case .pm25, .aqi:             return "Open-Meteo"
        case .heatIndex:              return "Derived"
        case .pollen:                 return "Seasonal estimate"
        case .ozone:                  return "Open-Meteo"
        case .weatherAlerts:          return "National Weather Service"
        }
    }

    var color: Color {
        switch self {
        case .temperature:    return .orange
        case .humidity:       return .blue
        case .pm25:           return .purple
        case .aqi:            return .teal
        case .heatIndex:      return .red
        case .pollen:         return .brown
        case .ozone:          return .cyan
        case .weatherAlerts:  return .red
        }
    }

    var shortName: String {
        switch self {
        case .temperature:    return "Temperature"
        case .humidity:       return "Humidity"
        case .pm25:           return "PM2.5"
        case .aqi:            return "Air Quality"
        case .heatIndex:      return "Heat Index"
        case .pollen:         return "Pollen"
        case .ozone:          return "Ozone"
        case .weatherAlerts:  return "Alerts"
        }
    }

    var factorDescription: String {
        switch self {
        case .temperature:
            return "Ambient air temperature measured at your current location."
        case .humidity:
            return "Relative humidity indicating the amount of moisture in the air."
        case .pm25:
            return "Concentration of fine particulate matter smaller than 2.5 micrometers."
        case .aqi:
            return "Composite index summarizing overall air quality conditions."
        case .heatIndex:
            return "Perceived temperature combining actual heat and relative humidity."
        case .pollen:
            return "Concentration of airborne pollen grains in the atmosphere."
        case .ozone:
            return "Ground-level ozone (smog), which builds up on hot, sunny days."
        case .weatherAlerts:
            return "Official heat, cold, and air quality warnings from the National Weather Service for your area."
        }
    }
}

struct ExposomeReading {
    let factor: ExposomeFactor
    let numericValue: Double
    let displayValue: String
    let timestamp: Date
    var detail: String? = nil   // extra info, like the nearest park or the alert text

    var isStale: Bool {
        Date().timeIntervalSince(timestamp) > 3600
    }

    var ageString: String {
        let interval = Date().timeIntervalSince(timestamp)
        if interval < 60 { return "just now" }
        let minutes = Int(interval / 60)
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = Int(interval / 3600)
        return "\(hours)h ago"
    }
}

enum ExposomeStatus {
    case loading
    case available(ExposomeReading)
    case notAvailable
    case failed(String, lastKnown: ExposomeReading?)
}
