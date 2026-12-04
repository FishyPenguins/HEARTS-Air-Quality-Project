import SwiftUI

// Profile (the circle in the top right).
// - Make your own profile and type in your own stats
// - Switch between your profile and the demo patients
// Profiles are saved to our digital twin database, so they show up on the clinician website too.
// Built with our own HEARTS cards instead of Apple's standard list.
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
        VStack(spacing: 0) {
            if editing {
                ProfileEditorView(store: store, existing: myProfile) {
                    editing = false
                    Task { patients = (try? await client.patients()) ?? patients }
                } cancel: {
                    editing = false
                }
            } else {
                SheetHeader(title: "Profile") { dismiss() }
                ScrollView {
                    VStack(spacing: 16) {
                        if let current { currentCard(current) }

                        Button {
                            editing = true
                        } label: {
                            Label(myProfile == nil ? "Make my own profile" : "Edit my profile",
                                  systemImage: myProfile == nil ? "person.crop.circle.badge.plus" : "pencil")
                        }
                        .buttonStyle(HeartsButtonStyle())

                        Text("Your profile is saved to the HEARTS clinician website so your doctors can review it. This is a class project, not a medical record.")
                            .font(.hearts(.subheadline))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        DarkCard(title: "Switch profile") {
                            if let myProfile {
                                profileRow(myProfile, label: "Me")
                            }
                            ForEach(patients.filter { $0.madeInApp != true }) { patient in
                                profileRow(patient, label: nil)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .task {
            patients = (try? await client.patients()) ?? []
        }
    }

    private func currentCard(_ current: TwinPatient) -> some View {
        DarkCard(title: current.madeInApp == true ? "You" : "Demo patient") {
            HStack(spacing: 16) {
                InitialsAvatar(name: current.name, color: current.madeInApp == true ? heartsRed : .gray, size: 76)
                VStack(alignment: .leading, spacing: 2) {
                    Text(current.name)
                        .font(.hearts(.title2, .heavy))
                    Text(current.madeInApp == true ? "Your profile" : "Not a real person")
                        .font(.hearts(.headline))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 6)

            // Stats as little tiles
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                statTile("Age", "\(current.age)")
                statTile("Heart failure class", "NYHA " + current.nyhaText)
                if let ef = current.ef { statTile("EF", "\(ef)%") }
                if let weight = current.weight { statTile("Weight", "\(Int(weight.rounded())) lb") }
                if let town = current.town { statTile("Town", town) }
                statTile("Water pills", current.takesWaterPills ? "Yes" : "No")
                statTile("Hospital, last 90 days", current.recentHospitalStay ? "Yes" : "No")
            }
            if let meds = current.meds, !meds.isEmpty {
                statTile("Medicines", meds)
            }
        }
    }

    private func statTile(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.hearts(.subheadline, .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.hearts(.title3, .heavy))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 16))
    }

    private func profileRow(_ patient: TwinPatient, label: String?) -> some View {
        Button {
            patientId = patient.id
        } label: {
            HStack(spacing: 14) {
                InitialsAvatar(name: patient.name, color: patient.madeInApp == true ? heartsRed : .gray, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(patient.name)
                        .font(.hearts(.title3, .bold))
                    Text((label.map { $0 + " · " } ?? "") + "Age \(patient.age) · NYHA \(patient.nyhaText)")
                        .font(.hearts(.subheadline))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: patient.id == patientId ? "heart.fill" : "heart")
                    .font(.title2)
                    .foregroundStyle(patient.id == patientId ? heartsRed : Color(white: 0.4))
            }
            .padding(10)
            .background(patient.id == patientId ? heartsRed.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(PressableStyle())
    }
}

// The form for making / editing your own profile (our own fields, not Apple's form)
struct ProfileEditorView: View {
    let store: PatientStore
    let existing: TwinPatient?
    let onSaved: () -> Void
    let cancel: () -> Void

    @State private var form = ProfileForm()
    @State private var saving = false
    @State private var errorText: String?
    @State private var confirmDelete = false

    private let nyhaWords = [
        (1, "No trouble with normal activity"),
        (2, "A little tired or short of breath with normal activity"),
        (3, "Tired or short of breath with light activity"),
        (4, "Symptoms even at rest")
    ]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: existing == nil ? "New profile" : "Edit profile",
                        leftTitle: "Back", leftAction: cancel) {
                cancel()
            }
            ScrollView {
                VStack(spacing: 16) {
                    DarkCard(title: "About you") {
                        field("Your name", text: $form.name)
                        numberRow("Age", value: $form.age, range: 18...110, step: 1, unit: "")
                        field("Town", text: $form.town)
                        field("ZIP code", text: $form.zip, keyboard: .numberPad)
                    }

                    DarkCard(title: "Heart failure class") {
                        Text("Pick the one that sounds most like you, or ask your doctor.")
                            .font(.hearts(.subheadline))
                            .foregroundStyle(.secondary)
                        ForEach(nyhaWords, id: \.0) { number, words in
                            Button {
                                form.nyhaClass = number
                            } label: {
                                HStack(spacing: 14) {
                                    Text(["I", "II", "III", "IV"][number - 1])
                                        .font(.hearts(.title3, .black))
                                        .frame(width: 44, height: 44)
                                        .background(form.nyhaClass == number ? heartsRed : Color(white: 0.22), in: Circle())
                                    Text(words)
                                        .font(.hearts(.headline, .semibold))
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                }
                                .padding(8)
                                .background(form.nyhaClass == number ? heartsRed.opacity(0.12) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }

                    DarkCard(title: "Ejection fraction (EF)") {
                        Toggle(isOn: $form.knowsEF) {
                            Text("I know my EF")
                                .font(.hearts(.title3, .semibold))
                        }
                        .toggleStyle(HeartsToggleStyle())
                        if form.knowsEF {
                            numberRow("EF", value: $form.ef, range: 10...75, step: 5, unit: "%")
                        }
                        Text("EF is how much blood your heart pumps out with each beat. A normal EF is 50% or higher. Your doctor can tell you yours.")
                            .font(.hearts(.subheadline))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    DarkCard(title: "Weight and medicines") {
                        field("Weight (lb)", text: $form.weight, keyboard: .decimalPad)
                        field("Medicines (like furosemide, metoprolol)", text: $form.meds)
                        Toggle(isOn: $form.takesWaterPills) {
                            Text("I take water pills")
                                .font(.hearts(.title3, .semibold))
                        }
                        .toggleStyle(HeartsToggleStyle())
                        Toggle(isOn: $form.recentHospitalStay) {
                            Text("I was in the hospital in the last 90 days")
                                .font(.hearts(.title3, .semibold))
                        }
                        .toggleStyle(HeartsToggleStyle())
                    }

                    if let errorText {
                        Text(errorText)
                            .font(.hearts(.headline))
                            .foregroundStyle(heartsRed)
                    }

                    Button {
                        save()
                    } label: {
                        Text(saving ? "Saving..." : "Save profile")
                    }
                    .buttonStyle(HeartsButtonStyle())
                    .disabled(!form.isReady || saving)
                    .opacity(form.isReady ? 1 : 0.5)

                    // Only profiles made in the app can be deleted (not the demo patients)
                    if let existing, existing.id.hasPrefix("me-") {
                        Button {
                            confirmDelete = true
                        } label: {
                            Text("Delete my profile")
                                .font(.hearts(.headline, .semibold))
                                .foregroundStyle(heartsRed)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 30)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if let existing { form = ProfileForm(patient: existing) }
        }
        .confirmationDialog("Delete your profile?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete profile", role: .destructive) { deleteProfile() }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("This removes your profile, weights, and saved questions. It can't be undone.")
        }
    }

    // A text box in our style
    private func field(_ label: String, text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.hearts(.subheadline, .semibold))
                .foregroundStyle(.secondary)
            TextField("", text: text)
                .font(.hearts(.title3, .semibold))
                .keyboardType(keyboard)
                .padding(14)
                .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    // A number with big - and + buttons (easier than Apple's small stepper)
    private func numberRow(_ label: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int, unit: String) -> some View {
        HStack {
            Text(label)
                .font(.hearts(.title3, .semibold))
            Spacer()
            Button {
                value.wrappedValue = max(range.lowerBound, value.wrappedValue - step)
            } label: {
                Image(systemName: "minus")
                    .font(.title3.weight(.bold))
                    .frame(width: 48, height: 48)
                    .background(Color(white: 0.22), in: Circle())
            }
            .buttonStyle(PressableStyle())
            Text("\(value.wrappedValue)\(unit)")
                .font(.hearts(.title2, .black))
                .frame(minWidth: 70)
            Button {
                value.wrappedValue = min(range.upperBound, value.wrappedValue + step)
            } label: {
                Image(systemName: "plus")
                    .font(.title3.weight(.bold))
                    .frame(width: 48, height: 48)
                    .background(heartsRed, in: Circle())
            }
            .buttonStyle(PressableStyle())
        }
    }

    private func deleteProfile() {
        guard let existing else { return }
        errorText = nil
        Task {
            do {
                try await store.deleteProfile(id: existing.id)
                onSaved()
            } catch {
                errorText = "Couldn't delete. Check your internet and try again."
            }
        }
    }

    private func save() {
        saving = true
        errorText = nil
        Task {
            do {
                try await store.saveProfile(form)
                onSaved()
            } catch {
                errorText = "Couldn't save. Check your internet and try again."
            }
            saving = false
        }
    }
}
