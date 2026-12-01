import SwiftUI
import Pow

// The patient app. Four tabs, each with one job:
//   Today     - how today is for you (one big answer) + the HEARTS heart
//   Ask HEARTS - the chatbot
//   Exposome  - every environment factor around you
//   My Week   - your last 7 days
struct PatientHomeView: View {
    enum PatientTab: Hashable { case today, chat, exposome, week }

    @AppStorage("twinPatientId") private var patientId = "demo-a"
    @State private var store = PatientStore()
    @State private var tab: PatientTab = .today
    @State private var pendingQuestion: String?

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "sun.max.fill", value: .today) {
                TodayView(store: store,
                          openChat: { question in
                              pendingQuestion = question
                              tab = .chat
                          },
                          openExposome: { tab = .exposome })
            }
            Tab("Ask HEARTS", systemImage: "heart.text.square.fill", value: .chat) {
                AgentChatView(environment: store.exposome.agentEnvironment,
                              pendingQuestion: $pendingQuestion,
                              showsClose: false)
            }
            Tab("Exposome", systemImage: "leaf.fill", value: .exposome) {
                ExposomeTabView(store: store)
            }
            Tab("My Week", systemImage: "calendar", value: .week) {
                MyWeekView(days: store.twin?.days ?? [], showsDone: false)
            }
        }
        .tint(.red)
        .onAppear { store.start() }
        .onChange(of: store.locationManager.location) { _, _ in
            Task { await store.refresh(force: false) }
        }
        .onChange(of: patientId) { _, _ in
            Task { await store.refresh(force: true) }
        }
    }
}

// MARK: - Today tab

struct TodayView: View {
    let store: PatientStore
    let openChat: (String?) -> Void
    let openExposome: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showSettings = false
    @State private var heartTaps = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header

                    // iPad: risk card and heart side by side. iPhone: stacked.
                    if sizeClass == .regular {
                        HStack(alignment: .top, spacing: 20) {
                            riskSection
                                .frame(maxWidth: .infinity)
                            heartButton
                                .frame(width: 320)
                        }
                    } else {
                        riskSection
                        heartButton
                    }

                    BigButton(title: "What should I do today?", subtitle: "Tips for today from your heart guidelines",
                              icon: "checklist", colors: [.blue, .indigo]) {
                        openChat("What should I do today to stay safe?")
                    }

                    concernsCard

                    if let twin = store.twin {
                        reasonsCard(twin)
                    }

                    emergencyNote
                }
                .padding(24)
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
            }
            .background(RiskBackground(level: store.twin?.risk.level ?? "low"))
            .refreshable { await store.refresh(force: true) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape.fill")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 14) {
            if let patient = store.twin?.patient {
                InitialsAvatar(name: patient.name, color: .blue, size: 58)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(greetingWord + (store.twin.map { ", " + $0.patient.firstName } ?? ""))
                    .font(.largeTitle.weight(.bold))
                    .fontDesign(.rounded)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()) + (store.twin?.patient.town.map { " · " + $0 } ?? ""))
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var riskSection: some View {
        if let twin = store.twin {
            todayCard(twin)
        } else if let errorText = store.errorText {
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.largeTitle)
                Text(errorText)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                Button("Try again") {
                    Task { await store.refresh(force: true) }
                }
                .font(.title3.weight(.semibold))
                .buttonStyle(.glassProminent)
            }
            .frame(maxWidth: .infinity, minHeight: 220)
            .padding(20)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28))
        } else {
            ProgressView("Checking today...")
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 240)
        }
    }

    // The big colored card: what today means for this patient
    private func todayCard(_ twin: Twin) -> some View {
        let message = PlainMessage(level: twin.risk.level)

        return VStack(alignment: .leading, spacing: 18) {
            Text("TODAY FOR YOU")
                .font(.headline.weight(.heavy))
                .opacity(0.85)
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: twin.risk.icon)
                    .font(.system(size: 46))
                    .symbolEffect(.breathe, options: .repeating)
                VStack(alignment: .leading, spacing: 6) {
                    Text(message.title)
                        .font(.largeTitle.weight(.heavy))
                        .fontDesign(.rounded)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(message.advice)
                        .font(.title3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Two small tiles: air and how it feels outside
            HStack(spacing: 12) {
                if let aqi = store.todayAQI {
                    infoTile {
                        Gauge(value: min(aqi, 300), in: 0...300) {
                            Text("AQI")
                        } currentValueLabel: {
                            Text("\(Int(aqi))")
                                .font(.headline)
                        }
                        .gaugeStyle(.accessoryCircular)
                        .tint(Gradient(colors: [.green, .yellow, .orange, .red, .purple]))
                    } label: {
                        Text("Air")
                            .font(.headline)
                        Text(airWords(aqi))
                            .font(.title3.weight(.semibold))
                    }
                }
                if let feels = store.todayFeelsLike {
                    infoTile {
                        Image(systemName: feels >= 90 ? "sun.max.fill" : feels <= 32 ? "snowflake" : "thermometer.medium")
                            .font(.system(size: 34))
                            .frame(width: 58, height: 58)
                    } label: {
                        Text("Feels like")
                            .font(.headline)
                        Text("\(Int(feels.rounded()))°F")
                            .font(.title3.weight(.semibold))
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(riskGradient(twin.risk.level), in: RoundedRectangle(cornerRadius: 30))
        .shadow(color: riskColor(twin.risk.level).opacity(0.35), radius: 18, y: 8)
    }

    // Small see-through tile inside the big card
    private func infoTile<Icon: View, Words: View>(@ViewBuilder icon: () -> Icon, @ViewBuilder label: () -> Words) -> some View {
        HStack(spacing: 12) {
            icon()
            VStack(alignment: .leading, spacing: 2) {
                label()
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 18))
    }

    // The HEARTS heart: tap it to open the chatbot
    private var heartButton: some View {
        Button {
            heartTaps += 1
            openChat(nil)
        } label: {
            VStack(spacing: 14) {
                ZStack {
                    // Soft rings that slowly grow, like a heartbeat
                    ForEach(0..<3) { ring in
                        Circle()
                            .stroke(Color.red.opacity(0.25), lineWidth: 3)
                            .frame(width: 170, height: 170)
                            .phaseAnimator([false, true]) { circle, grown in
                                circle
                                    .scaleEffect(grown ? 1.35 : 0.9)
                                    .opacity(grown ? 0 : 0.8)
                            } animation: { _ in
                                .easeOut(duration: 2.4).delay(Double(ring) * 0.8)
                            }
                    }
                    Image(systemName: "heart.fill")
                        .font(.system(size: 100, weight: .bold))
                        .foregroundStyle(LinearGradient(colors: [.pink, .red, Color(red: 0.7, green: 0, blue: 0.15)],
                                                        startPoint: .topLeading, endPoint: .bottomTrailing))
                        .shadow(color: .red.opacity(0.45), radius: 20, y: 10)
                        .symbolEffect(.bounce, options: .repeat(.periodic(delay: 1.2)))
                    Image(systemName: "ellipsis.message.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(y: -4)
                }
                .frame(width: 230, height: 220)

                Text("Ask HEARTS")
                    .font(.title.weight(.heavy))
                    .fontDesign(.rounded)
                Text("Tap the heart to chat about your day")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 30))
        }
        .buttonStyle(.plain)
        .changeEffect(.spray(origin: .center) {
            Image(systemName: "heart.fill").foregroundStyle(.red)
        }, value: heartTaps)
        .sensoryFeedback(.impact(weight: .medium), trigger: heartTaps)
        .accessibilityLabel("Ask HEARTS")
    }

    // "Watch out for" - the parts of the exposome that are bad right now
    private var concernsCard: some View {
        Button(action: openExposome) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(store.concerns.isEmpty ? "Your exposome looks good" : "Watch out for")
                        .font(.title2.weight(.bold))
                        .fontDesign(.rounded)
                    Spacer()
                    Text("See all")
                        .font(.headline)
                        .foregroundStyle(.blue)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.blue)
                }
                if store.concerns.isEmpty {
                    Text("Air, heat, cold, noise, and the rest are all okay around you right now.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.concerns.prefix(4)) { item in
                        HStack(spacing: 14) {
                            Image(systemName: item.factor.symbolName)
                                .font(.title2)
                                .foregroundStyle(item.factor.color)
                                .frame(width: 36)
                            Text(item.factor.shortName)
                                .font(.title3.weight(.semibold))
                            Spacer()
                            Text(item.rating.word)
                                .font(.headline)
                                .foregroundStyle(item.rating.color)
                        }
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 26))
        }
        .buttonStyle(.plain)
    }

    // "Why" card with an icon for each reason
    private func reasonsCard(_ twin: Twin) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(twin.risk.reasons.isEmpty ? "Nothing is raising your risk" : "Why today matters for you")
                .font(.title2.weight(.bold))
                .fontDesign(.rounded)
            if twin.risk.reasons.isEmpty {
                Text("Your air and weather have been good this week. Keep checking each morning.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            ForEach(twin.risk.reasons.prefix(4), id: \.self) { reason in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: reasonIcon(reason.text))
                        .font(.title2)
                        .foregroundStyle(riskColor(twin.risk.level))
                        .frame(width: 34)
                    Text(reason.text)
                        .font(.title3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26))
    }

    private var emergencyNote: some View {
        HStack(spacing: 12) {
            Image(systemName: "phone.fill")
                .font(.title2)
            Text("Chest pain, fainting, or can't breathe? Call 911.")
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.red)
        .padding(18)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular.tint(.red.opacity(0.12)), in: RoundedRectangle(cornerRadius: 22))
    }

    private var greetingWord: String {
        let hour = Calendar.current.component(.hour, from: Date())
        if hour < 12 { return "Good morning" }
        if hour < 17 { return "Good afternoon" }
        return "Good evening"
    }
}

// MARK: - Exposome tab

struct ExposomeTabView: View {
    let store: PatientStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Everything around you that can affect your heart. HEARTS looks at all of these together, not one at a time.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        if let updated = store.lastUpdated {
                            Label("Updated " + updated.formatted(date: .omitted, time: .shortened), systemImage: "clock")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ExposomeGridView(statuses: store.exposome.statuses, showsHeader: false)
                }
                .padding(24)
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
            }
            .background(RiskBackground(level: store.twin?.risk.level ?? "low"))
            .navigationTitle("Your exposome")
            .refreshable { await store.refresh(force: true) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await store.refresh(force: true) }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
            }
        }
    }
}

// What we tell the patient for each risk level (no numbers, no medical words)
struct PlainMessage {
    let title: String
    let advice: String

    init(level: String) {
        switch level {
        case "high":
            title = "Be careful today"
            advice = "Stay inside when you can and keep activity light. Call your care team if you feel worse than usual."
        case "medium":
            title = "Take it easy today"
            advice = "Go slower outside and take breaks. Pay attention to how you feel."
        default:
            title = "Today looks good"
            advice = "Enjoy your day. Check back tomorrow morning."
        }
    }
}

// AQI number -> words a patient understands
func airWords(_ aqi: Double) -> String {
    switch aqi {
    case ..<51: return "Good"
    case ..<101: return "Okay"
    case ..<151: return "Unhealthy for you"
    case ..<201: return "Unhealthy"
    case ..<301: return "Very unhealthy"
    default: return "Dangerous"
    }
}

#Preview {
    PatientHomeView()
}
