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
    }
}

// One exposome factor that needs attention
struct ExposomeConcern: Identifiable {
    let factor: ExposomeFactor
    let rating: ExposomeRating
    var id: ExposomeFactor { factor }
}
