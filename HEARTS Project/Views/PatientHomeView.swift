import SwiftUI
import Charts
import Pow

// The patient app. Looks like the Apple Fitness summary screen:
// black background, big title, dark cards, and a floating tab bar.
// The big heart in the middle of the tab bar opens the HEARTS chat.
//   Today     - how today is for you
//   Exposome  - every environment factor around you
//   (heart)   - Ask HEARTS (the chatbot)
//   My Week   - your last 7 days + weight
//   Alerts    - warnings and notifications
struct PatientHomeView: View {
    enum PatientTab: Hashable { case today, exposome, week, alerts }

    @AppStorage("twinPatientId") private var patientId = "demo-a"
    @AppStorage("biggerText") private var biggerText = false
    @State private var store = PatientStore()
    @State private var tab: PatientTab = .today
    @State private var showChat = false
    @State private var showProfile = false
    @State private var showSettings = false
    @State private var pendingQuestion: String?

    var body: some View {
        let actions = HeaderActions(openProfile: { showProfile = true },
                                    openSettings: { showSettings = true })

        Group {
            switch tab {
            case .today:
                TodayView(store: store, actions: actions,
                          openChat: { question in
                              pendingQuestion = question
                              showChat = true
                          },
                          openTab: { tab = $0 })
            case .exposome:
                ExposomeTabView(store: store, actions: actions)
            case .week:
                MyWeekView(store: store, actions: actions)
            case .alerts:
                AlertsView(store: store, actions: actions)
            }
        }
        .safeAreaInset(edge: .bottom) {
            HeartTabBar(tab: $tab, alertCount: store.activeAlerts.count) {
                pendingQuestion = nil
                showChat = true
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .dynamicTypeSize(biggerText ? .xxLarge : .large)
        .fullScreenCover(isPresented: $showChat) {
            AgentChatView(environment: store.exposome.agentEnvironment,
                          pendingQuestion: $pendingQuestion,
                          showsClose: true)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showProfile) {
            ProfileView(store: store)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onAppear { store.start() }
        .onChange(of: store.locationManager.location) { _, _ in
            Task { await store.refresh(force: false) }
        }
        .onChange(of: patientId) { _, _ in
            Task { await store.refresh(force: true) }
        }
    }
}

// MARK: - The floating tab bar with the big heart

struct HeartTabBar: View {
    @Binding var tab: PatientHomeView.PatientTab
    var alertCount = 0
    let openChat: () -> Void

    @State private var heartTaps = 0

    var body: some View {
        HStack(spacing: 0) {
            tabButton(.today, title: "Today", icon: "sun.max.fill")
            tabButton(.exposome, title: "Exposome", icon: "leaf.fill")
            heartButton
            tabButton(.week, title: "My Week", icon: "calendar")
            tabButton(.alerts, title: "Alerts", icon: "bell.fill", badge: alertCount)
        }
        .padding(.horizontal, 8)
        .frame(height: 80)
        .glassEffect(.regular, in: Capsule())
        .frame(maxWidth: 680)
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }

    private func tabButton(_ value: PatientHomeView.PatientTab, title: String, icon: String, badge: Int = 0) -> some View {
        let picked = tab == value
        return Button {
            tab = value
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text("\(badge)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(.red, in: Circle())
                                .offset(x: 10, y: -6)
                        }
                    }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(picked ? Color.pink : Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(picked ? Color.white.opacity(0.12) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: picked)
    }

    // The big glowing heart that sticks up out of the bar
    private var heartButton: some View {
        Button {
            heartTaps += 1
            openChat()
        } label: {
            ZStack {
                // Slow "heartbeat" ring behind the heart
                Circle()
                    .stroke(Color.red.opacity(0.5), lineWidth: 3)
                    .frame(width: 92, height: 92)
                    .phaseAnimator([false, true]) { ring, grown in
                        ring.scaleEffect(grown ? 1.3 : 0.95).opacity(grown ? 0 : 0.9)
                    } animation: { _ in .easeOut(duration: 1.8) }
                Circle()
                    .fill(LinearGradient(colors: [.pink, .red, Color(red: 0.6, green: 0, blue: 0.15)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 88, height: 88)
                    .shadow(color: .red.opacity(0.6), radius: 16, y: 4)
                Image(systemName: "heart.fill")
                    .font(.system(size: 42, weight: .bold))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce, options: .repeat(.periodic(delay: 1.4)))
            }
            .offset(y: -22)
            .frame(width: 96)
        }
        .buttonStyle(.plain)
        .changeEffect(.spray(origin: .center) {
            Image(systemName: "heart.fill").foregroundStyle(.red)
        }, value: heartTaps)
        .sensoryFeedback(.impact(weight: .medium), trigger: heartTaps)
        .accessibilityLabel("Ask HEARTS")
    }
}

// MARK: - Today tab

struct TodayView: View {
    let store: PatientStore
    let actions: HeaderActions
    let openChat: (String?) -> Void
    let openTab: (PatientHomeView.PatientTab) -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showWeight = false

    private var columns: [GridItem] {
        sizeClass == .regular
            ? [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]
            : [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(title: "Today",
                             subtitle: Date.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
                                + (store.twin?.patient.town.map { " · " + $0 } ?? ""),
                             patientName: store.twin?.patient.name,
                             actions: actions)

                if let errorText = store.errorText, store.twin == nil {
                    errorCard(errorText)
                }

                heartCheckCard

                LazyVGrid(columns: columns, spacing: 14) {
                    airCard
                    heatCard
                    adviceCard
                    watchOutCard
                    weightCard
                    askCard
                }

                if let twin = store.twin {
                    reasonsCard(twin)
                }

                emergencyNote
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await store.refresh(force: true) }
        .sheet(isPresented: $showWeight) {
            WeightEntrySheet(store: store)
        }
    }

    // MARK: Heart check (the "activity rings" card)

    private var ringValues: (risk: Double, air: Double, heat: Double) {
        let points = Double(store.twin?.risk.points ?? 0)
        let aqi = store.todayAQI ?? 0
        let feels = store.todayFeelsLike ?? 70
        // Heat ring fills up for hot AND cold days (both are hard on the heart)
        let heat = feels >= 70 ? (feels - 70) / 35 : (70 - feels) / 50
        return (min(points / 8, 1), min(aqi / 200, 1), min(max(heat, 0), 1))
    }

    private var heartCheckCard: some View {
        let level = store.twin?.risk.level ?? "low"
        let message = PlainMessage(level: level)

        return DarkCard(title: "Heart Check") {
            HStack(spacing: 24) {
                ZStack {
                    RingView(progress: ringValues.risk, color: .pink, size: 190, width: 24)
                    RingView(progress: ringValues.air, color: Color(red: 0.6, green: 1, blue: 0.2), size: 138, width: 24)
                    RingView(progress: ringValues.heat, color: .cyan, size: 86, width: 24)
                }
                .frame(width: 200, height: 200)

                VStack(alignment: .leading, spacing: 14) {
                    ringLabel("Risk", value: (store.twin?.risk.level ?? "—").capitalized, color: .pink)
                    ringLabel("Air", value: store.todayAQI.map { "\(Int($0)) AQI" } ?? "—", color: Color(red: 0.6, green: 1, blue: 0.2))
                    ringLabel("Heat", value: store.todayFeelsLike.map { "\(Int($0.rounded()))°F" } ?? "—", color: .cyan)
                }
                Spacer(minLength: 0)
            }

            Text(message.title)
                .font(.title.weight(.heavy))
                .fontDesign(.rounded)
                .foregroundStyle(riskColor(level))
                .padding(.top, 4)
            Text("The fuller a ring, the more strain on your heart today.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
    }

    private func ringLabel(_ name: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name)
                .font(.title3)
                .foregroundStyle(.white)
            Text(value)
                .font(.title2.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(color)
        }
    }

    // MARK: Small cards

    private var airCard: some View {
        Button { openTab(.exposome) } label: {
            DarkCard(title: "Air Quality", showsArrow: true, minHeight: 270) {
                Text("Today")
                    .font(.title3)
                if let aqi = store.todayAQI {
                    Text("\(Int(aqi))")
                        .font(.system(size: 52, weight: .semibold, design: .rounded))
                        .foregroundStyle(aqiColor(aqi))
                    Text(airWords(aqi))
                        .font(.headline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("—").font(.system(size: 52, weight: .semibold, design: .rounded))
                }
                MiniWeekBars(values: (store.twin?.days ?? []).map { ($0.shortName, $0.aqi ?? 0) },
                             color: { aqiColor($0) })
            }
        }
        .buttonStyle(.plain)
    }

    private var heatCard: some View {
        Button { openTab(.exposome) } label: {
            DarkCard(title: "Feels Like", showsArrow: true, minHeight: 270) {
                Text("Today")
                    .font(.title3)
                if let feels = store.todayFeelsLike {
                    Text("\(Int(feels.rounded()))°")
                        .font(.system(size: 52, weight: .semibold, design: .rounded))
                        .foregroundStyle(feels >= 90 ? .orange : feels <= 32 ? .cyan : .yellow)
                    Text(feels >= 90 ? "Hot" : feels <= 32 ? "Freezing" : "Comfortable")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("—").font(.system(size: 52, weight: .semibold, design: .rounded))
                }
                MiniWeekBars(values: (store.twin?.days ?? []).map { ($0.shortName, $0.heatIndex ?? $0.tempHigh ?? 0) },
                             color: { $0 >= 90 ? .orange : $0 <= 40 ? .cyan : .yellow })
            }
        }
        .buttonStyle(.plain)
    }

    private var adviceCard: some View {
        let level = store.twin?.risk.level ?? "low"
        let message = PlainMessage(level: level)
        return Button { openChat("What should I do today to stay safe?") } label: {
            DarkCard(title: "Today's Tip", showsArrow: true, minHeight: 270) {
                Image(systemName: store.twin?.risk.icon ?? "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(riskColor(level))
                    .symbolEffect(.breathe, options: .repeating)
                    .padding(.vertical, 6)
                Text(message.advice)
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("Tap for more tips")
                    .font(.headline)
                    .foregroundStyle(.pink)
            }
        }
        .buttonStyle(.plain)
    }

    private var watchOutCard: some View {
        Button { openTab(.exposome) } label: {
            DarkCard(title: "Watch Out", showsArrow: true, minHeight: 270) {
                if store.concerns.isEmpty {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.green)
                        .padding(.vertical, 6)
                    Text("Everything around you looks okay right now.")
                        .font(.title3)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(store.concerns.prefix(4)) { item in
                        HStack(spacing: 10) {
                            Image(systemName: item.factor.symbolName)
                                .font(.title3)
                                .foregroundStyle(item.factor.color)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.factor.shortName)
                                    .font(.headline)
                                Text(item.rating.word)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(item.rating.color)
                            }
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var weightCard: some View {
        let weights = store.weights
        return Button { showWeight = true } label: {
            DarkCard(title: "Weight", showsArrow: true, minHeight: 270) {
                Text(weights.last.map { $0.day == todayString ? "Today" : "Last weigh-in" } ?? "Today")
                    .font(.title3)
                if let last = weights.last {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(Int(last.pounds.rounded()))")
                            .font(.system(size: 52, weight: .semibold, design: .rounded))
                            .foregroundStyle(.purple)
                        Text("LB")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.purple)
                    }
                    if weights.count >= 2 {
                        let change = last.pounds - weights[weights.count - 2].pounds
                        Text(change >= 0 ? "Up \(String(format: "%.1f", change)) lb" : "Down \(String(format: "%.1f", -change)) lb")
                            .font(.headline)
                            .foregroundStyle(change >= 3 ? .red : .secondary)
                    }
                } else {
                    Image(systemName: "scalemass.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.purple)
                        .padding(.vertical, 6)
                    Text("Weigh yourself each morning. Tap to add it.")
                        .font(.title3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var askCard: some View {
        DarkCard(title: "Ask HEARTS", minHeight: 270) {
            ForEach(["Is it safe to walk today?", "What should I watch for?"], id: \.self) { question in
                Button {
                    openChat(question)
                } label: {
                    HStack {
                        Text(question)
                            .font(.headline)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.pink)
                    }
                    .padding(12)
                    .background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // "Why" card with an icon for each reason
    private func reasonsCard(_ twin: Twin) -> some View {
        DarkCard(title: twin.risk.reasons.isEmpty ? "Nothing is raising your risk" : "Why today matters") {
            if twin.risk.reasons.isEmpty {
                Text("Your air and weather have been good this week. Keep checking each morning.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            ForEach(twin.risk.reasons.prefix(5), id: \.self) { reason in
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
    }

    private func errorCard(_ text: String) -> some View {
        DarkCard(title: "Can't connect") {
            Text(text)
                .font(.title3)
            Button("Try again") {
                Task { await store.refresh(force: true) }
            }
            .font(.title3.weight(.semibold))
            .buttonStyle(.glassProminent)
        }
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
        .background(Color.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 24))
    }

    private var todayString: String {
        Date().formatted(.iso8601.year().month().day())
    }
}

// One ring like the Apple Fitness activity rings
struct RingView: View {
    let progress: Double
    let color: Color
    var size: CGFloat = 120
    var width: CGFloat = 20

    @State private var shown = 0.0

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.2), lineWidth: width)
            Circle()
                .trim(from: 0, to: shown)
                .stroke(color.gradient, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.spring(duration: 1.4)) { shown = max(progress, 0.02) }
        }
        .onChange(of: progress) { _, newValue in
            withAnimation(.spring(duration: 1)) { shown = max(newValue, 0.02) }
        }
    }
}

// Little bar chart at the bottom of a card (like the step count card)
struct MiniWeekBars: View {
    let values: [(String, Double)]
    let color: (Double) -> Color

    var body: some View {
        if values.isEmpty {
            EmptyView()
        } else {
            Chart(values.indices, id: \.self) { index in
                BarMark(x: .value("Day", values[index].0 + "\(index)"),
                        y: .value("Value", values[index].1))
                    .foregroundStyle(color(values[index].1).gradient)
                    .cornerRadius(4)
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let label = value.as(String.self) {
                            Text(String(label.prefix(1)))
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
            }
            .frame(height: 70)
            .padding(.top, 4)
        }
    }
}

// MARK: - Exposome tab

struct ExposomeTabView: View {
    let store: PatientStore
    let actions: HeaderActions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(title: "Exposome",
                             subtitle: store.lastUpdated.map { "Updated " + $0.formatted(date: .omitted, time: .shortened) } ?? "Everything around you",
                             patientName: store.twin?.patient.name,
                             actions: actions)
                Text("Everything around you that can affect your heart. HEARTS looks at all of these together. Tap one to learn more.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                ExposomeGridView(statuses: store.exposome.statuses, showsHeader: false)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await store.refresh(force: true) }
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
