import SwiftUI

// Settings: switch between patient / caregiver and pick the demo patient
struct SettingsView: View {
    @AppStorage("appRole") private var role = ""
    @AppStorage("twinPatientId") private var patientId = "demo-a"
    @Environment(\.dismiss) private var dismiss

    @State private var patients: [TwinPatient] = []
    private let client = TwinClient()

    var body: some View {
        NavigationStack {
            Form {
                Section("Who is using the app") {
                    Picker("Using the app as", selection: $role) {
                        Text("Patient").tag("patient")
                        Text("Caregiver").tag("caregiver")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section {
                    Picker("Patient", selection: $patientId) {
                        ForEach(patients) { patient in
                            Text(patient.name).tag(patient.id)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Demo patient")
                } footer: {
                    Text("These are fake patients for our demo. No real patient data is used.")
                }

                Section {
                    Button("Reset demo weeks") {
                        Task { try? await client.resetDemo() }
                    }
                }
            }
            .font(.title3)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.title3.weight(.semibold))
                }
            }
            .task {
                patients = (try? await client.patients()) ?? []
            }
        }
    }
}
