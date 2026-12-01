import Foundation

// Talks to the digital twin part of our RAG agent.
// The twin lives in a Cloudflare D1 database that the agent reads and writes.

struct TwinClient {

    // Same Cloudflare Worker as the chat, just different routes
    let baseURL = heartsAgentURL.deletingLastPathComponent()

    // List of demo patients
    func patients() async throws -> [TwinPatient] {
        let list: TwinPatientList = try await get("twin/patients")
        return list.patients
    }

    // One patient's twin (profile + last week + risk)
    func twin(for patientId: String) async throws -> Twin {
        try await get("twin?patientId=\(patientId)")
    }

    // Save what the app saw today so the twin remembers it
    func saveReading(for patientId: String, environment: [String: Double]) async throws -> Twin {
        try await post("twin/reading", body: ["patientId": patientId, "environment": environment])
    }

    // "What if tomorrow looked like this?"
    func whatIf(for patientId: String, aqi: Double, heatIndexF: Double, lowF: Double) async throws -> TwinRisk {
        let tomorrow = ["aqi": aqi, "temperatureF": heatIndexF, "heatIndexF": heatIndexF, "lowF": lowF]
        let reply: TwinWhatIfReply = try await post("twin/whatif", body: ["patientId": patientId, "tomorrow": tomorrow])
        return reply.risk
    }

    // Puts the demo patients' pretend weeks back
    func resetDemo() async throws {
        let _: [String: Bool] = try await post("twin/reset", body: [:])
    }

    // MARK: - Care team (caregiver screen)

    // Every patient with their risk and last question
    func careOverview() async throws -> [CarePatient] {
        let overview: CareOverview = try await get("care/overview")
        return overview.patients
    }

    // Questions newer than "after" (0 = the latest 50)
    func careFeed(after: Int) async throws -> [CareQuestion] {
        let feed: CareFeed = try await get("care/feed?after=\(after)")
        return feed.questions
    }

    // The care team website (open in Safari to show on a big screen)
    var careWebsite: URL {
        URL(string: "care", relativeTo: baseURL)!.absoluteURL
    }

    // MARK: - Sending requests

    private func get<T: Decodable>(_ path: String) async throws -> T {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw HeartsAgentError(message: "Bad twin URL")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        return try await send(request)
    }

    private func post<T: Decodable>(_ path: String, body: [String: Any]) async throws -> T {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw HeartsAgentError(message: "Bad twin URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(request)
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await URLSession.shared.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if statusCode != 200 {
            if let errorReply = try? JSONDecoder().decode(AgentErrorReply.self, from: data) {
                throw HeartsAgentError(message: errorReply.error)
            }
            throw HeartsAgentError(message: "The twin returned an error (\(statusCode)).")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
