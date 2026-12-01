import Foundation

// These match what our RAG agent sends back from the /care routes (see rag-agent/worker.js).
// Used by the caregiver screen.

// One patient on the caregiver screen
struct CarePatient: Codable, Identifiable {
    let patient: TwinPatient
    let risk: TwinRisk
    let days: [TwinDay]
    let lastQuestion: CareLastQuestion?
    let questionCount: Int

    var id: String { patient.id }
}

struct CareLastQuestion: Codable {
    let askedAt: String
    let question: String

    enum CodingKeys: String, CodingKey {
        case askedAt = "asked_at"
        case question
    }
}

struct CareOverview: Codable {
    let patients: [CarePatient]
}

// One question a patient asked the agent (+ the answer they got)
struct CareQuestion: Codable, Identifiable {
    let id: Int
    let patientId: String
    let askedAt: String
    let question: String
    let answer: String?
    let riskLevel: String?
    let aqi: Double?
    let sources: String?
    let name: String?

    enum CodingKeys: String, CodingKey {
        case id, question, answer, aqi, sources, name
        case patientId = "patient_id"
        case askedAt = "asked_at"
        case riskLevel = "risk_level"
    }
}

struct CareFeed: Codable {
    let questions: [CareQuestion]
}

// "2026-11-30T15:04:10.959Z" -> "5 min ago"
func timeAgo(_ iso: String) -> String {
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = parser.date(from: iso) else { return "" }
    if Date().timeIntervalSince(date) < 60 { return "just now" }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .full
    return formatter.localizedString(for: date, relativeTo: Date())
}
