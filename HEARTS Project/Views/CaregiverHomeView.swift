import SwiftUI
import Charts

// The caregiver / care team app (made for iPad).
// Left side: risk counts, every demo patient (highest risk first), and the live question feed.
// Right side: whatever you picked - one patient's twin and questions, or all questions.
// It checks for new questions every few seconds. The same data is on the website at /care.
struct CaregiverHomeView: View {
    enum Pick: Hashable {
        case allQuestions
        case patient(String)
    }

    @AppStorage("twinPatientId") private var patientId = "demo-a"

    @State private var patients: [CarePatient] = []
    @State private var questions: [CareQuestion] = []
    @State private var lastId = 0
    @State private var newIds: Set<Int> = []
    @State private var isConnected = false
    @State private var search = ""
    @State private var pick: Pick? = .allQuestions
    @State private var showArea = false
    @State private var showSettings = false

    private let client = TwinClient()

    var body: some View {
        NavigationSplitView {
            List(selection: $pick) {
                Section {
                    summaryTiles
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    NavigationLink(value: Pick.allQuestions) {
                        Label {
                            HStack {
                                Text("All questions")
                                Spacer()
                                if !newIds.isEmpty {
                                    Text("New")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(.blue, in: Capsule())
                                }
                            }
                        } icon: {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                        }
                        .font(.headline)
                    }
                }

                Section("Patients (highest risk first)") {
                    ForEach(shownPatients) { item in
                        NavigationLink(value: Pick.patient(item.patient.id)) {
                            patientRow(item)
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Find a patient")
            .navigationTitle("Care Team")
            .refreshable { await loadPatients() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Label(isConnected ? "Live" : "Connecting", systemImage: "circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isConnected ? Color.green : Color.secondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Area conditions map", systemImage: "map") { showArea = true }
                        Link(destination: client.careWebsite) {
                            Label("Open care website", systemImage: "safari")
                        }
                        Button("Settings", systemImage: "gearshape") { showSettings = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        } detail: {
            switch pick {
            case .patient(let id):
                if let item = patients.first(where: { $0.patient.id == id }) {
                    CarePatientDetailView(item: item,
                                          questions: questions.filter { $0.patientId == id },
                                          newIds: newIds)
                } else {
                    ContentUnavailableView("Patient not found", systemImage: "person.crop.circle.badge.questionmark")
                }
            default:
                QuestionFeedView(questions: questions, newIds: newIds)
            }
        }
        .task {
            await loadPatients()
            // Keep checking for new questions while this screen is open
            while !Task.isCancelled {
                await loadNewQuestions()
                try? await Task.sleep(for: .seconds(4))
            }
        }
        .sheet(isPresented: $showArea) {
            ExposomeDashboardView()
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }

    // MARK: - Sidebar pieces

    // Three tiles at the top: how many patients are high / medium / low
    private var summaryTiles: some View {
        HStack(spacing: 10) {
            countTile("High", level: "high", icon: "exclamationmark.triangle.fill")
            countTile("Medium", level: "medium", icon: "exclamationmark.circle.fill")
            countTile("Low", level: "low", icon: "checkmark.circle.fill")
        }
        .padding(.vertical, 4)
    }

    private func countTile(_ title: String, level: String, icon: String) -> some View {
        let count = patients.filter { $0.risk.level == level }.count
        return VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(riskColor(level))
            Text("\(count)")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(riskColor(level).opacity(0.12)), in: RoundedRectangle(cornerRadius: 18))
    }

    private func patientRow(_ item: CarePatient) -> some View {
        HStack(spacing: 12) {
            InitialsAvatar(name: item.patient.name, color: riskColor(item.risk.level), size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.patient.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(item.risk.reasons.first?.text ?? "Nothing raising risk")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(item.lastQuestion.map { "Asked \(timeAgo($0.askedAt))" } ?? "No questions yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            RiskBadge(level: item.risk.level)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Data

    private var shownPatients: [CarePatient] {
        search.isEmpty ? patients : patients.filter { $0.patient.name.localizedCaseInsensitiveContains(search) }
    }

    private func loadPatients() async {
        if let list = try? await client.careOverview() {
            patients = list
        }
    }

    // Only asks for questions newer than the last one we have
    private func loadNewQuestions() async {
        do {
            let fresh = try await client.careFeed(after: lastId)
            isConnected = true
            guard !fresh.isEmpty else { return }
            if lastId > 0 {
                // Highlight the new ones and update the patients' "last question"
                newIds = Set(fresh.map(\.id))
                await loadPatients()
            }
            questions = Array((fresh + questions).prefix(200))
            lastId = questions.first?.id ?? lastId
        } catch {
            isConnected = false
        }
    }
}

// MARK: - One patient

struct CarePatientDetailView: View {
    let item: CarePatient
    let questions: [CareQuestion]
    let newIds: Set<Int>

    @AppStorage("twinPatientId") private var patientId = "demo-a"
    @State private var showTwin = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                riskCard
                weekCard
                profileCard
                questionsCard
            }
            .padding(24)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(RiskBackground(level: item.risk.level))
        .navigationTitle(item.patient.firstName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    patientId = item.patient.id
                    showTwin = true
                } label: {
                    Label("Full twin and what-if", systemImage: "person.crop.circle.badge.clock")
                }
            }
        }
        .sheet(isPresented: $showTwin) {
            TwinView()
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            InitialsAvatar(name: item.patient.name, color: riskColor(item.risk.level), size: 70)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.patient.name)
                    .font(.largeTitle.weight(.bold))
                    .fontDesign(.rounded)
                Text("Age \(item.patient.age) · NYHA class \(item.patient.nyhaText) · ZIP \(item.patient.zip)")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            RiskBadge(level: item.risk.level, large: true)
        }
    }

    private var riskCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Risk this week")
                    .font(.title2.weight(.bold))
                Spacer()
                Text("\(item.risk.points) points")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(riskColor(item.risk.level))
            }
            if item.risk.reasons.isEmpty {
                Text("Nothing is raising this patient's risk right now.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            ForEach(item.risk.reasons, id: \.self) { reason in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: reasonIcon(reason.text))
                        .font(.title3)
                        .foregroundStyle(riskColor(item.risk.level))
                        .frame(width: 30)
                    Text(reason.text)
                        .font(.title3)
                    Spacer()
                    Text("+\(reason.points)")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
            if let estimate = item.risk.airEstimate, estimate.extraRiskPercent > 0 {
                Label(estimate.explanation, systemImage: "chart.line.uptrend.xyaxis")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26))
    }

    // Air quality each day (bars) with the "unhealthy for heart patients" line at 100
    private var weekCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Last 7 days")
                .font(.title2.weight(.bold))
            Chart {
                ForEach(item.days) { day in
                    BarMark(x: .value("Day", day.day), y: .value("AQI", day.aqi ?? 0))
                        .foregroundStyle(aqiColor(day.aqi ?? 0).gradient)
                        .cornerRadius(6)
                }
                RuleMark(y: .value("Limit", 100))
                    .foregroundStyle(.red.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("AQI 100")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
            }
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let date = value.as(String.self), let day = item.days.first(where: { $0.day == date }) {
                            Text(day.shortName)
                        }
                    }
                }
            }
            .frame(height: 200)

            // Temperatures under the chart
            HStack {
                ForEach(item.days) { day in
                    VStack(spacing: 2) {
                        Text(day.shortName)
                            .font(.caption.weight(.semibold))
                        Text(day.tempHigh.map { "\(Int($0))°" } ?? "—")
                            .font(.subheadline)
                        Text(day.tempLow.map { "\(Int($0))°" } ?? "—")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(22)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26))
    }

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("About")
                .font(.title2.weight(.bold))
            Label(item.patient.takesWaterPills ? "Takes water pills" : "No water pills", systemImage: "pills.fill")
            Label(item.patient.recentHospitalStay ? "Recent hospital stay" : "No recent hospital stay", systemImage: "cross.case.fill")
            if let notes = item.patient.notes {
                Label(notes, systemImage: "note.text")
            }
            Text("Demo patient. Not a real person.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .font(.title3)
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26))
    }

    private var questionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Questions asked (\(item.questionCount))")
                .font(.title2.weight(.bold))
            if questions.isEmpty {
                Text("No questions yet. They show up here live when this patient asks HEARTS something.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            ForEach(questions) { question in
                QuestionCard(question: question, isNew: newIds.contains(question.id), showsName: false)
            }
        }
    }
}

// MARK: - All questions

struct QuestionFeedView: View {
    let questions: [CareQuestion]
    let newIds: Set<Int>

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if questions.isEmpty {
                    ContentUnavailableView("No questions yet",
                                           systemImage: "bubble.left.and.bubble.right",
                                           description: Text("When a patient asks HEARTS something, it shows up here right away."))
                }
                ForEach(questions) { question in
                    QuestionCard(question: question, isNew: newIds.contains(question.id), showsName: true)
                }
            }
            .padding(24)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(RiskBackground(level: "low"))
        .navigationTitle("All questions")
    }
}

// One question + the answer HEARTS gave
struct QuestionCard: View {
    let question: CareQuestion
    let isNew: Bool
    let showsName: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if showsName {
                    InitialsAvatar(name: question.name ?? "?", color: riskColor(question.riskLevel ?? "low"), size: 34)
                    Text(question.name ?? question.patientId)
                        .font(.headline)
                }
                Text(timeAgo(question.askedAt))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let aqi = question.aqi {
                    Text("· AQI \(Int(aqi))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isNew {
                    Text("NEW")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(.blue)
                }
                if let level = question.riskLevel {
                    RiskBadge(level: level)
                }
            }
            Text(question.question)
                .font(.title3.weight(.bold))
            if let answer = question.answer {
                Text(answer.replacingOccurrences(of: "**", with: ""))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(.quaternary).frame(width: 3)
                    }
            }
            if let sources = question.sources, !sources.isEmpty {
                Label(sources, systemImage: "book.closed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(isNew ? .regular.tint(.blue.opacity(0.15)) : .regular, in: RoundedRectangle(cornerRadius: 22))
    }
}

// Small colored "HIGH / MEDIUM / LOW" pill
struct RiskBadge: View {
    let level: String
    var large = false

    var body: some View {
        Text(level.uppercased())
            .font((large ? Font.headline : Font.caption).weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, large ? 14 : 8)
            .padding(.vertical, large ? 6 : 3)
            .background(riskColor(level).gradient, in: Capsule())
    }
}

#Preview {
    CaregiverHomeView()
}
