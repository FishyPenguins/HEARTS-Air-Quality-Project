import CoreLocation
import Foundation
import Observation

// Everything the patient screens share: where they are, their exposome today, and their twin.
// One copy is made in PatientHomeView and passed to each tab.
@Observable
@MainActor
final class PatientStore {
    let locationManager = LocationManager()
    let exposome = ExposomeService()
    var twin: Twin?
    var errorText: String?
    var lastUpdated: Date?

    private let twinClient = TwinClient()

    var patientId: String {
        UserDefaults.standard.string(forKey: "twinPatientId") ?? "demo-a"
    }

    // Live number from the sensors if we have it, otherwise what the twin saved today
    var todayAQI: Double? {
        exposome.agentEnvironment["aqi"] ?? twin?.days.last?.aqi
    }

    var todayFeelsLike: Double? {
        let env = exposome.agentEnvironment
        return env["heatIndexF"] ?? env["temperatureF"] ?? twin?.days.last?.heatIndex
    }

    // Exposome factors that are "Watch out" or worse right now, worst first
    var concerns: [ExposomeConcern] {
        ExposomeFactor.allCases
            .map { ExposomeConcern(factor: $0, rating: ExposomeRating(factor: $0, status: exposome.statuses[$0] ?? .loading)) }
            .filter { $0.rating.level >= 1 }
            .sorted { $0.rating.level > $1.rating.level }
    }

    func start() {
        locationManager.requestLocation()
        Task { await loadTwin() }
    }

    func loadTwin() async {
        do {
            twin = try await twinClient.twin(for: patientId)
            errorText = nil
        } catch {
            // Our own profile was deleted somewhere else, so go back to the demo patient
            if patientId.hasPrefix("me-"), (error as? HeartsAgentError)?.message == "No patient with that ID" {
                UserDefaults.standard.removeObject(forKey: "myProfileId")
                UserDefaults.standard.removeObject(forKey: "twinPatientId")
                twin = try? await twinClient.twin(for: patientId)
                if twin != nil { errorText = nil; return }
            }
            if twin == nil { errorText = "Couldn't load today's information. Check your internet connection." }
        }
    }

    // Gets the latest exposome, saves it to the twin, and shows the updated twin
    func refresh(force: Bool) async {
        if let location = locationManager.location {
            if force {
                await exposome.forceRefresh(location: location)
            } else {
                await exposome.refresh(location: location)
            }
            lastUpdated = Date()
        }
        let environment = exposome.agentEnvironment
        if !environment.isEmpty, let updated = try? await twinClient.saveReading(for: patientId, environment: environment) {
            twin = updated
            errorText = nil
        } else {
            await loadTwin()
        }

        // Send a notification if the air, heat, or weather is bad (switches are in Settings)
        NotificationManager.shared.checkConditions(environment: environment, riskLevel: twin?.risk.level)

        // Write tomorrow morning's risk notification from the forecast
        NotificationManager.shared.lastLocation = locationManager.location
        NotificationManager.shared.lastPatientId = patientId
        await MorningBriefing.update(location: locationManager.location, patientId: patientId)
    }

    // MARK: - Weight and profile

    var weights: [TwinWeight] {
        twin?.weights ?? []
    }

    func saveWeight(_ pounds: Double) async {
        if let updated = try? await twinClient.saveWeight(for: patientId, pounds: pounds) {
            twin = updated
        }
    }

    // Saves the patient's own profile and switches the app over to it
    func saveProfile(_ form: ProfileForm) async throws {
        let saved = try await twinClient.saveProfile(form)
        UserDefaults.standard.set(saved.patient.id, forKey: "myProfileId")
        UserDefaults.standard.set(saved.patient.id, forKey: "twinPatientId")
        twin = saved
        await refresh(force: false)
    }

    // Deletes the patient's own profile (here and in the cloud). If it was the one on screen,
    // the app goes back to the first demo patient.
    func deleteProfile(id: String) async throws {
        guard id.hasPrefix("me-") else { return }
        try await twinClient.deleteProfile(id: id)
        UserDefaults.standard.removeObject(forKey: "myProfileId")
        if patientId == id {
            UserDefaults.standard.removeObject(forKey: "twinPatientId")
            twin = nil
        }
        await loadTwin()
    }

    // Live warnings for the Alerts tab (from the weather service + our exposome checks)
    var activeAlerts: [(icon: String, color: String, title: String, detail: String)] {
        var list: [(icon: String, color: String, title: String, detail: String)] = []
        let env = exposome.agentEnvironment
        if case .available(let reading) = exposome.statuses[.weatherAlerts], let detail = reading.detail,
           env["heatAlert"] == 1 || env["coldAlert"] == 1 || env["airAlert"] == 1 {
            list.append(("exclamationmark.triangle.fill", "red", "Weather service alert", detail))
        }
        if let aqi = todayAQI, aqi > 100 {
            list.append(("aqi.high", "orange", "Unhealthy air (AQI \(Int(aqi)))", "Keep time outside short and easy. Watch for shortness of breath, coughing, or chest pain."))
        }
        if let feels = todayFeelsLike, feels >= 90 {
            list.append(("sun.max.fill", "orange", "Hot outside (\(Int(feels.rounded()))°F)", "Stay in air conditioning when you can and rest often."))
        }
        if let feels = todayFeelsLike, feels <= 32 {
            list.append(("snowflake", "blue", "Freezing outside (\(Int(feels.rounded()))°F)", "Dress warm and avoid hard work outside, like shoveling snow."))
        }
        if twin?.risk.level == "high" {
            list.append(("heart.fill", "red", "High risk day", "A few things are adding up today. Take it easy and call your care team if you feel worse."))
        }
        return list
    }
}

// One exposome factor that needs attention
struct ExposomeConcern: Identifiable {
    let factor: ExposomeFactor
    let rating: ExposomeRating
    var id: ExposomeFactor { factor }
}
