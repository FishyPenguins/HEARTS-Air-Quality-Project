import Foundation
import SwiftUI

// These match what our RAG agent sends back from the /twin routes (see rag-agent/worker.js).
// A "digital twin" = a virtual copy of one patient: who they are + their last week of air/weather.

// Who the patient is (demo patients only for now)
struct TwinPatient: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let age: Int
    let nyhaClass: Int
    let zip: String
    let takesWaterPills: Bool
    let recentHospitalStay: Bool
    let notes: String?
    // These are only filled in for profiles a patient made in the app
    let ef: Int?
    let weight: Double?
    let meds: String?
    let townName: String?
    let madeInApp: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, age, nyhaClass, zip, takesWaterPills, recentHospitalStay, notes
        case ef, weight, meds, madeInApp
        case townName = "town"
    }

    // NYHA class 1-4 written as I, II, III, IV
    var nyhaText: String {
        ["I", "II", "III", "IV"][max(0, min(3, nyhaClass - 1))]
    }
}

// One day of air + weather for the patient
struct TwinDay: Codable, Identifiable {
    let day: String          // "2026-11-29"
    let aqi: Double?
    let pm25: Double?
    let tempHigh: Double?
    let tempLow: Double?
    let heatIndex: Double?

    var id: String { day }

    // "Mon", "Tue", ... for the chart
    var shortName: String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: day) else { return day }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }

    // "Today", "Yesterday", or "Monday" for the patient's week list
    var fullName: String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: day) else { return day }
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }
}

// One reason the risk went up, like "4 bad-air days in the last week" (+2)
struct TwinReason: Codable, Hashable {
    let text: String
    let points: Int
}

// Rough estimate from the research (Chen et al. 2023)
struct TwinAirEstimate: Codable {
    let averagePm25: Double
    let extraRiskPercent: Double
    let explanation: String
}

struct TwinRisk: Codable {
    let level: String        // "low", "medium", or "high"
    let points: Int
    let reasons: [TwinReason]
    let airEstimate: TwinAirEstimate?

    var color: Color {
        switch level {
        case "high": return .red
        case "medium": return .orange
        default: return .green
        }
    }

    var icon: String {
        switch level {
        case "high": return "exclamationmark.triangle.fill"
        case "medium": return "exclamationmark.circle.fill"
        default: return "checkmark.circle.fill"
        }
    }
}

// One weigh-in (the patient types it in on the My Week tab)
struct TwinWeight: Codable, Identifiable {
    let day: String
    let pounds: Double
    var id: String { day }

    var shortName: String {
        TwinDay(day: day, aqi: nil, pm25: nil, tempHigh: nil, tempLow: nil, heatIndex: nil).shortName
    }
}

// Everything about one patient's twin
struct Twin: Codable {
    let patient: TwinPatient
    let days: [TwinDay]
    let weights: [TwinWeight]?
    let risk: TwinRisk
}

struct TwinPatientList: Codable {
    let patients: [TwinPatient]
}

struct TwinWhatIfReply: Codable {
    let risk: TwinRisk
}

// EPA colors for the AQI chart
func aqiColor(_ aqi: Double) -> Color {
    switch aqi {
    case ..<51: return .green
    case ..<101: return .yellow
    case ..<151: return .orange
    case ..<201: return .red
    case ..<301: return .purple
    default: return Color(red: 0.5, green: 0, blue: 0.14) // maroon
    }
}
