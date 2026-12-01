import SwiftUI
import Charts

// The "My Twin" screen.
// Shows the patient's digital twin: who they are, their risk this week and why,
// a chart of their last week, and "what if" sliders for tomorrow.
struct TwinView: View {
    // Which demo patient we're looking at (saved so the chat and dashboard use the same one)
    @AppStorage("twinPatientId") private var patientId = "demo-a"

    @Environment(\.dismiss) private var dismiss
    @State private var patients: [TwinPatient] = []
    @State private var twin: Twin?
    @State private var isLoading = false
    @State private var errorText: String?

    // What-if sliders
    @State private var whatIfAQI: Double = 50
    @State private var whatIfHeat: Double = 75
    @State private var whatIfLow: Double = 45
    @State private var whatIfRisk: TwinRisk?
    @State private var isCheckingWhatIf = false

    private let client = TwinClient()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    patientPicker

                    if let errorText {
                        errorCard(errorText)
                    }

                    if let twin {
                        riskCard(twin.risk)
                        weekCard(twin.days)
                        profileCard(twin.patient)
                        whatIfCard
                    } else if isLoading {
                        ProgressView("Loading your twin...")
                            .padding(.top, 40)
                    }

                    Text("This is an estimate based on published research, not a medical prediction. Demo patients only. For chest pain or severe trouble breathing, call 911.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("My Twin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            Task { await loadTwin() }
                        }
                        Button("Reset demo weeks", systemImage: "arrow.counterclockwise") {
                            Task {
                                try? await client.resetDemo()
                                await loadTwin()
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .task {
                await loadPatients()
                await loadTwin()
            }
            .onChange(of: patientId) { _, _ in
                whatIfRisk = nil
                Task { await loadTwin() }
            }
        }
    }

    // MARK: - Pieces

    private var patientPicker: some View {
        HStack {
            Image(systemName: "person.crop.circle.fill")
                .font(.title2)
                .foregroundStyle(.blue)
            Picker("Patient", selection: $patientId) {
                ForEach(patients) { patient in
                    Text(patient.name).tag(patient.id)
                }
            }
            .pickerStyle(.menu)
            Spacer()
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    // Big card at the top: low / medium / high and the reasons
    private func riskCard(_ risk: TwinRisk) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: risk.icon)
                    .font(.system(size: 34))
                    .foregroundStyle(risk.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week's risk")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(risk.level.capitalized)
                        .font(.title.weight(.bold))
                        .foregroundStyle(risk.color)
                }
                Spacer()
                Text("\(risk.points) pts")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(risk.color.opacity(0.15), in: Capsule())
            }

            if risk.reasons.isEmpty {
                Text("Nothing is raising your risk right now. Keep checking the air each day.")
                    .font(.subheadline)
            } else {
                Text("Why:")
                    .font(.subheadline.weight(.semibold))
                ForEach(risk.reasons, id: \.text) { reason in
                    HStack(alignment: .top, spacing: 8) {
                        Text("+\(reason.points)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(risk.color)
                            .frame(width: 26, alignment: .leading)
                        Text(reason.text)
                            .font(.subheadline)
                    }
                }
            }

            if let estimate = risk.airEstimate, estimate.extraRiskPercent > 0 {
                Divider()
                Label(estimate.explanation, systemImage: "aqi.medium")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    // Chart of the last week: AQI bars (EPA colors) + temperature line
    private func weekCard(_ days: [TwinDay]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your past week")
                .font(.headline)

            Text("Air quality (AQI)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Chart {
                ForEach(days) { day in
                    if let aqi = day.aqi {
                        BarMark(x: .value("Day", day.shortName), y: .value("AQI", aqi))
                            .foregroundStyle(aqiColor(aqi))
                            .cornerRadius(4)
                    }
                }
                // AQI over 100 = unhealthy for people with heart disease
                RuleMark(y: .value("Unhealthy", 100))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) {
                        Text("100 = unhealthy for heart patients")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
            .frame(height: 160)

            Text("Temperature (°F)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Chart {
                ForEach(days) { day in
                    if let high = day.heatIndex ?? day.tempHigh {
                        LineMark(x: .value("Day", day.shortName), y: .value("°F", high))
                            .foregroundStyle(by: .value("Type", "Feels like"))
                            .symbol(.circle)
                    }
                    if let low = day.tempLow {
                        LineMark(x: .value("Day", day.shortName), y: .value("°F", low))
                            .foregroundStyle(by: .value("Type", "Low"))
                            .symbol(.circle)
                    }
                }
            }
            .chartForegroundStyleScale(["Feels like": Color.red, "Low": Color.blue])
            .frame(height: 140)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func profileCard(_ patient: TwinPatient) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Who the twin is")
                .font(.headline)
            profileRow("Age", "\(patient.age)")
            profileRow("Heart failure class", patient.nyhaText)
            profileRow("Zip code", patient.zip)
            profileRow("Takes water pills", patient.takesWaterPills ? "Yes" : "No")
            profileRow("Recent hospital stay", patient.recentHospitalStay ? "Yes" : "No")
            if let notes = patient.notes {
                Text(notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func profileRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold)
        }
        .font(.subheadline)
    }

    // Sliders to try out "what if tomorrow is like this?"
    private var whatIfCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What if tomorrow...")
                .font(.headline)

            sliderRow("Air quality (AQI)", value: $whatIfAQI, range: 0...300, unit: "")
            sliderRow("Feels like", value: $whatIfHeat, range: 10...115, unit: "°F")
            sliderRow("Overnight low", value: $whatIfLow, range: -10...80, unit: "°F")

            Button {
                Task { await checkWhatIf() }
            } label: {
                HStack {
                    if isCheckingWhatIf { ProgressView() }
                    Text("See tomorrow's risk")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isCheckingWhatIf)

            if let risk = whatIfRisk {
                HStack(spacing: 8) {
                    Image(systemName: risk.icon)
                        .foregroundStyle(risk.color)
                    Text("Tomorrow would be \(Text(risk.level.uppercased()).bold().foregroundStyle(risk.color)) (\(risk.points) pts)")
                }
                .font(.subheadline)
                ForEach(risk.reasons, id: \.text) { reason in
                    Text("• \(reason.text)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func sliderRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.subheadline)
                Spacer()
                Text("\(Int(value.wrappedValue))\(unit)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            Slider(value: value, in: range, step: 1)
        }
    }

    private func errorCard(_ text: String) -> some View {
        Label(text, systemImage: "wifi.exclamationmark")
            .font(.subheadline)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Loading

    private func loadPatients() async {
        if let list = try? await client.patients() {
            patients = list
        }
    }

    private func loadTwin() async {
        isLoading = true
        errorText = nil
        do {
            let result = try await client.twin(for: patientId)
            twin = result
            // Start the sliders at the most recent day's values
            if let latest = result.days.last {
                whatIfAQI = latest.aqi ?? whatIfAQI
                whatIfHeat = latest.heatIndex ?? latest.tempHigh ?? whatIfHeat
                whatIfLow = latest.tempLow ?? whatIfLow
            }
        } catch {
            errorText = "Couldn't load the twin. \(error.localizedDescription)"
        }
        isLoading = false
    }

    private func checkWhatIf() async {
        isCheckingWhatIf = true
        do {
            whatIfRisk = try await client.whatIf(for: patientId, aqi: whatIfAQI, heatIndexF: whatIfHeat, lowF: whatIfLow)
        } catch {
            errorText = "Couldn't check tomorrow. \(error.localizedDescription)"
        }
        isCheckingWhatIf = false
    }
}

#Preview {
    TwinView()
}
