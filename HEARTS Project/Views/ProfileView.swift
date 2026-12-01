import SwiftUI

// Profile (the circle in the top right).
// - Make your own profile and type in your own stats
// - Switch between your profile and the demo patients
// Profiles are saved to our digital twin database, so they show up on the clinician website too.
struct ProfileView: View {
    let store: PatientStore

    @AppStorage("twinPatientId") private var patientId = "demo-a"
    @AppStorage("myProfileId") private var myProfileId = ""
    @Environment(\.dismiss) private var dismiss

    @State private var patients: [TwinPatient] = []
    @State private var editing = false
    private let client = TwinClient()

    private var current: TwinPatient? { store.twin?.patient }
    private var myProfile: TwinPatient? { patients.first { $0.id == myProfileId } }

    var body: some View {
        NavigationStack {
            List {
                // Who you're looking at right now
                if let current {
                    Section {
                        VStack(spacing: 10) {
                            InitialsAvatar(name: current.name, color: current.madeInApp == true ? .pink : .gray, size: 90)
                            Text(current.name)
                                .font(.title.weight(.bold))
                                .fontDesign(.rounded)
                                .multilineTextAlignment(.center)
                            Text(current.madeInApp == true ? "Your profile" : "Demo patient (not a real person)")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .listRowBackground(Color.clear)
                    }

                    Section("Stats") {
                        statRow("Age", "\(current.age)")
                        statRow("Heart failure class", "NYHA " + current.nyhaText)
                        if let ef = current.ef { statRow("Ejection fraction (EF)", "\(ef)%") }
                        if let weight = current.weight { statRow("Weight", "\(Int(weight.rounded())) lb") }
                        if let town = current.town { statRow("Town", town) }
                        statRow("Water pills", current.takesWaterPills ? "Yes" : "No")
                        statRow("Hospital stay in last 90 days", current.recentHospitalStay ? "Yes" : "No")
                        if let meds = current.meds, !meds.isEmpty { statRow("Medicines", meds) }
                    }
                }

                Section {
                    Button {
                        editing = true
                    } label: {
                        Label(myProfile == nil ? "Make my own profile" : "Edit my profile",
                              systemImage: myProfile == nil ? "person.crop.circle.badge.plus" : "pencil.circle.fill")
                            .font(.title3.weight(.semibold))
                    }
                } footer: {
                    Text("Your profile is saved to the HEARTS clinician website so your doctors can review it. This is a class project, not a medical record.")
                }

                Section("Switch profile") {
                    if let myProfile {
                        profileRow(myProfile, label: "Me")
                    }
                    ForEach(patients.filter { $0.madeInApp != true }) { patient in
                        profileRow(patient, label: nil)
                    }
                }
            }
            .font(.title3)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.title3.weight(.semibold))
                }
            }
            .navigationDestination(isPresented: $editing) {
                ProfileEditorView(store: store, existing: myProfile) {
                    Task { patients = (try? await client.patients()) ?? patients }
                }
            }
            .task {
                patients = (try? await client.patients()) ?? []
            }
        }
        .preferredColorScheme(.dark)
    }

    private func statRow(_ name: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(name)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func profileRow(_ patient: TwinPatient, label: String?) -> some View {
        Button {
            patientId = patient.id
        } label: {
            HStack(spacing: 14) {
                InitialsAvatar(name: patient.name, color: patient.madeInApp == true ? .pink : .gray, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(patient.name)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                    Text((label.map { $0 + " · " } ?? "") + "Age \(patient.age) · NYHA \(patient.nyhaText)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if patient.id == patientId {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.pink)
                }
            }
        }
    }
}

// The form for making / editing your own profile
struct ProfileEditorView: View {
    let store: PatientStore
    let existing: TwinPatient?
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var form = ProfileForm()
    @State private var saving = false
    @State private var errorText: String?

    private let nyhaWords = [
        1: "I – No trouble with normal activity",
        2: "II – A little tired or short of breath with normal activity",
        3: "III – Tired or short of breath with light activity",
        4: "IV – Symptoms even at rest"
    ]

    var body: some View {
        Form {
            Section("About you") {
                TextField("Your name", text: $form.name)
                    .textContentType(.name)
                Stepper("Age: \(form.age)", value: $form.age, in: 18...110)
                TextField("Town", text: $form.town)
                TextField("ZIP code", text: $form.zip)
                    .keyboardType(.numberPad)
            }

            Section {
                Picker("Class", selection: $form.nyhaClass) {
                    ForEach(1...4, id: \.self) { number in
                        Text(nyhaWords[number] ?? "").tag(number)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Heart failure class (NYHA)")
            } footer: {
                Text("Pick the one that sounds most like you, or ask your doctor.")
            }

            Section {
                Toggle("I know my EF", isOn: $form.knowsEF)
                if form.knowsEF {
                    Stepper("EF: \(form.ef)%", value: $form.ef, in: 10...75, step: 5)
                }
            } header: {
                Text("Ejection fraction (EF)")
            } footer: {
                Text("EF is how much blood your heart pumps out with each beat. A normal EF is 50% or higher. Your doctor can tell you yours.")
            }

            Section("Weight and medicines") {
                HStack {
                    TextField("Weight", text: $form.weight)
                        .keyboardType(.decimalPad)
                    Text("lb").foregroundStyle(.secondary)
                }
                TextField("Medicines (like furosemide, metoprolol)", text: $form.meds, axis: .vertical)
                    .lineLimit(1...4)
                Toggle("I take water pills", isOn: $form.takesWaterPills)
                Toggle("I was in the hospital in the last 90 days", isOn: $form.recentHospitalStay)
            }

            if let errorText {
                Section {
                    Text(errorText).foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    save()
                } label: {
                    Text(saving ? "Saving..." : "Save profile")
                        .font(.title3.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.glassProminent)
                .tint(.pink)
                .disabled(!form.isReady || saving)
                .listRowBackground(Color.clear)
            }
        }
        .font(.title3)
        .navigationTitle(existing == nil ? "New profile" : "Edit profile")
        .onAppear {
            if let existing { form = ProfileForm(patient: existing) }
        }
    }

    private func save() {
        saving = true
        errorText = nil
        Task {
            do {
                try await store.saveProfile(form)
                onSaved()
                dismiss()
            } catch {
                errorText = "Couldn't save. Check your internet and try again."
            }
            saving = false
        }
    }
}
