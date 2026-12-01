import Foundation

// Basic patient info we send to the agent with each question.
// Only fake/demo patients for now until we have a HIPAA-safe setup.
struct PatientProfile: Codable {
    var condition: String
    var ageRange: String?
    var takesWaterPills: Bool
    var notes: String?

    static let demo = PatientProfile(
        condition: "heart failure",
        ageRange: "65-74",
        takesWaterPills: true,
        notes: "Demo patient (not a real person)"
    )
}

// What the patient fills in on the "My profile" screen
struct ProfileForm {
    var id: String?          // "me-..." once it has been saved
    var name = ""
    var age = 70
    var town = ""
    var zip = ""
    var nyhaClass = 2
    var knowsEF = false
    var ef = 40
    var weight = ""
    var meds = ""
    var takesWaterPills = false
    var recentHospitalStay = false

    init() {}

    // Fill the form from a profile that was already saved
    init(patient: TwinPatient) {
        id = patient.id
        name = patient.name
        age = patient.age
        town = patient.townName ?? ""
        zip = patient.zip
        nyhaClass = patient.nyhaClass
        if let savedEF = patient.ef {
            knowsEF = true
            ef = savedEF
        }
        weight = patient.weight.map { String(Int($0.rounded())) } ?? ""
        meds = patient.meds ?? ""
        takesWaterPills = patient.takesWaterPills
        recentHospitalStay = patient.recentHospitalStay
    }

    var isReady: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // What we send to the agent (POST /twin/profile)
    var body: [String: Any] {
        var data: [String: Any] = [
            "name": name.trimmingCharacters(in: .whitespaces),
            "age": age,
            "town": town,
            "zip": zip,
            "nyhaClass": nyhaClass,
            "meds": meds,
            "takesWaterPills": takesWaterPills,
            "recentHospitalStay": recentHospitalStay,
            "notes": "Made in the HEARTS app"
        ]
        if let id { data["id"] = id }
        if knowsEF { data["ef"] = ef }
        if let pounds = Double(weight) { data["weight"] = pounds }
        return data
    }
}
