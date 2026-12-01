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
    @AppStorage("askedForNotifications") private var askedForNotifications = false
    @AppStorage("notificationsOn") private var notificationsOn = false
    @State private var store = PatientStore()
    @State private var tab: PatientTab = .today
    @State private var showChat = false
    @State private var showProfile = false
    @State private var showSettings = false
    @State private var pendingQuestion: String?

    var body: some View {
        let actions = HeaderActions(openProfile: { showProfile = true },
                                    openSettings: { showSettings = true })

        // All four tabs stay loaded and we just show the picked one.
        // (Rebuilding a tab every time you switched is what caused the pause.)
        ZStack {
            TodayView(store: store, actions: actions, isVisible: tab == .today,
                      openChat: { question in
                          pendingQuestion = question
                          showChat = true
                      },
                      openTab: { tab = $0 })
                .tabLayer(tab == .today)
            ExposomeTabView(store: store, actions: actions)
                .tabLayer(tab == .exposome)
            MyWeekView(store: store, actions: actions)
                .tabLayer(tab == .week)
            AlertsView(store: store, actions: actions)
                .tabLayer(tab == .alerts)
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
        .task {
            // Notifications matter for heart patients, so ask the first time the app opens
            if !askedForNotifications {
                askedForNotifications = true
                if await NotificationManager.shared.askPermission() {
                    notificationsOn = true
                    await store.refresh(force: false)
                }
            }
        }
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
        // The heart is part of the bar's layout (not floating over the screen),
        // so taps near it can't fall through to a card underneath.
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 30)
                .fill(Color(white: 0.12))
                .overlay(RoundedRectangle(cornerRadius: 30).stroke(Color.white.opacity(0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.6), radius: 20, y: 6)
                .frame(height: 78)

            HStack(alignment: .bottom, spacing: 0) {
                tabButton(.today, title: "Today", icon: "sun.max.fill")
                tabButton(.exposome, title: "Exposome", icon: "leaf.fill")
                heartButton
                tabButton(.week, title: "My Week", icon: "calendar")
                tabButton(.alerts, title: "Alerts", icon: "bell.fill", badge: alertCount)
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 104)
        .contentShape(Rectangle())   // the whole bar area belongs to the bar
        .frame(maxWidth: 680)
        .padding(.horizontal, 14)
        .padding(.bottom, 2)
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
                                .font(.hearts(.caption2, .bold))
                                .foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(heartsRed, in: Circle())
                                .offset(x: 10, y: -6)
                        }
                    }
                Text(title)
                    .font(.hearts(.caption, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(picked ? heartsRed : Color(white: 0.75))
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(picked ? heartsRed.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())   // tap anywhere in the tab, not just on the icon
            .padding(.bottom, 8)
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: picked)
    }

    // The big heart in the middle (it rises a little above the bar)
    private var heartButton: some View {
        Button {
            heartTaps += 1
            openChat()
        } label: {
            ZStack {
                Circle()
                    .stroke(heartsRed.opacity(0.5), lineWidth: 3)
                    .frame(width: 86, height: 86)
                    .phaseAnimator([false, true]) { ring, grown in
                        ring.scaleEffect(grown ? 1.25 : 0.95).opacity(grown ? 0 : 0.9)
                    } animation: { _ in .easeOut(duration: 1.8) }
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.45, blue: 0.5), heartsRed, Color(red: 0.7, green: 0.05, blue: 0.2)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 82, height: 82)
                    .overlay(Circle().stroke(Color.black, lineWidth: 5))
                    .shadow(color: heartsRed.opacity(0.5), radius: 14, y: 4)
                Image(systemName: "heart.fill")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce, options: .repeat(.periodic(delay: 1.4)))
            }
            .frame(width: 96, height: 100)
            .contentShape(Circle())
            .padding(.bottom, 4)
        }
        .buttonStyle(PressableStyle())
        .changeEffect(.spray(origin: .center) {
            Image(systemName: "heart.fill").foregroundStyle(heartsRed)
        }, value: heartTaps)
        .sensoryFeedback(.impact(weight: .medium), trigger: heartTaps)
        .accessibilityLabel("Ask HEARTS")
    }
}

extension View {
    // Shows a tab when it's picked and hides it (without throwing it away) when it's not
    func tabLayer(_ visible: Bool) -> some View {
        self
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
            .zIndex(visible ? 1 : 0)
    }
}

// MARK: - Today tab

struct TodayView: View {
    let store: PatientStore
    let actions: HeaderActions
    var isVisible = true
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

    // MARK: Heart check (the filling heart)

    private var heartCheckCard: some View {
        let level = store.twin?.risk.level ?? "low"
        let points = store.twin?.risk.points ?? 0
        let color = heartColor(points: points)
        let message = PlainMessage(level: level)

        return DarkCard(title: "Heart Check") {
            HStack(spacing: 24) {
                FillingHeart(fill: heartFill(points: points), color: color, paused: !isVisible,
                             beatsPerMinute: level == "high" ? 100 : level == "medium" ? 80 : 60,
                             size: sizeClass == .regular ? 230 : 170)

                VStack(alignment: .leading, spacing: 14) {
                    Text(message.title)
                        .font(.hearts(.title, .heavy))
                            .foregroundStyle(color)
                        .fixedSize(horizontal: false, vertical: true)
                    if let aqi = store.todayAQI {
                        readingRow("aqi.medium", "Air", "\(Int(aqi)) · " + airWords(aqi), aqiColor(aqi))
                    }
                    if let feels = store.todayFeelsLike {
                        readingRow("thermometer.medium", "Feels like", "\(Int(feels.rounded()))°F",
                                   feels >= 90 ? .orange : feels <= 32 ? .cyan : .green)
                    }
                }
                Spacer(minLength: 0)
            }

            HeartScale(fill: heartFill(points: points))
                .padding(.top, 6)

            Text(message.advice)
                .font(.hearts(.title3))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func readingRow(_ icon: String, _ name: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .font(.hearts(.headline))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.hearts(.title3, .bold))
            }
        }
    }

    // MARK: Small cards

    private var airCard: some View {
        Button { openTab(.exposome) } label: {
            DarkCard(title: "Air Quality", showsArrow: true, minHeight: 270) {
                Text("Today")
                    .font(.hearts(.title3))
                if let aqi = store.todayAQI {
                    Text("\(Int(aqi))")
                        .font(.hearts(size: 52, .semibold))
                        .foregroundStyle(aqiColor(aqi))
                    Text(airWords(aqi))
                        .font(.hearts(.headline))
                        .foregroundStyle(.secondary)
                } else {
                    Text("—").font(.hearts(size: 52, .semibold))
                }
                MiniWeekBars(values: (store.twin?.days ?? []).map { ($0.shortName, $0.aqi ?? 0) },
                             color: { aqiColor($0) })
            }
        }
        .buttonStyle(PressableStyle())
    }

    private var heatCard: some View {
        Button { openTab(.exposome) } label: {
            DarkCard(title: "Feels Like", showsArrow: true, minHeight: 270) {
                Text("Today")
                    .font(.hearts(.title3))
                if let feels = store.todayFeelsLike {
                    Text("\(Int(feels.rounded()))°")
                        .font(.hearts(size: 52, .semibold))
                        .foregroundStyle(feels >= 90 ? .orange : feels <= 32 ? .cyan : .yellow)
                    Text(feels >= 90 ? "Hot" : feels <= 32 ? "Freezing" : "Comfortable")
                        .font(.hearts(.headline))
                        .foregroundStyle(.secondary)
                } else {
                    Text("—").font(.hearts(size: 52, .semibold))
                }
                MiniWeekBars(values: (store.twin?.days ?? []).map { ($0.shortName, $0.heatIndex ?? $0.tempHigh ?? 0) },
                             color: { $0 >= 90 ? .orange : $0 <= 40 ? .cyan : .yellow })
            }
        }
        .buttonStyle(PressableStyle())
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
                    .font(.hearts(.title3))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("Tap for more tips")
                    .font(.hearts(.headline))
                    .foregroundStyle(heartsRed)
            }
        }
        .buttonStyle(PressableStyle())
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
                        .font(.hearts(.title3))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(store.concerns.prefix(4)) { item in
                        HStack(spacing: 10) {
                            Image(systemName: item.factor.symbolName)
                                .font(.hearts(.title3))
                                .foregroundStyle(item.factor.color)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.factor.shortName)
                                    .font(.hearts(.headline))
                                Text(item.rating.word)
                                    .font(.hearts(.subheadline, .semibold))
                                    .foregroundStyle(item.rating.color)
                            }
                        }
                    }
                }
            }
        }
        .buttonStyle(PressableStyle())
    }

    private var weightCard: some View {
        let weights = store.weights
        return Button { showWeight = true } label: {
            DarkCard(title: "Weight", showsArrow: true, minHeight: 270) {
                Text(weights.last.map { $0.day == todayString ? "Today" : "Last weigh-in" } ?? "Today")
                    .font(.hearts(.title3))
                if let last = weights.last {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(Int(last.pounds.rounded()))")
                            .font(.hearts(size: 52, .semibold))
                            .foregroundStyle(.purple)
                        Text("LB")
                            .font(.hearts(.title2, .bold))
                            .foregroundStyle(.purple)
                    }
                    if weights.count >= 2 {
                        let change = last.pounds - weights[weights.count - 2].pounds
                        Text(change >= 0 ? "Up \(String(format: "%.1f", change)) lb" : "Down \(String(format: "%.1f", -change)) lb")
                            .font(.hearts(.headline))
                            .foregroundStyle(change >= 3 ? .red : .secondary)
                    }
                } else {
                    Image(systemName: "scalemass.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.purple)
                        .padding(.vertical, 6)
                    Text("Weigh yourself each morning. Tap to add it.")
                        .font(.hearts(.title3))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .buttonStyle(PressableStyle())
    }

    private var askCard: some View {
        DarkCard(title: "Ask HEARTS", minHeight: 270) {
            ForEach(["Is it safe to walk today?", "What should I watch for?"], id: \.self) { question in
                Button {
                    openChat(question)
                } label: {
                    HStack {
                        Text(question)
                            .font(.hearts(.headline))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.hearts(.title2))
                            .foregroundStyle(heartsRed)
                    }
                    .padding(12)
                    .background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    // "Why" card with an icon for each reason
    private func reasonsCard(_ twin: Twin) -> some View {
        DarkCard(title: twin.risk.reasons.isEmpty ? "Nothing is raising your risk" : "Why today matters") {
            if twin.risk.reasons.isEmpty {
                Text("Your air and weather have been good this week. Keep checking each morning.")
                    .font(.hearts(.title3))
                    .foregroundStyle(.secondary)
            }
            ForEach(twin.risk.reasons.prefix(5), id: \.self) { reason in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: reasonIcon(reason.text))
                        .font(.hearts(.title2))
                        .foregroundStyle(riskColor(twin.risk.level))
                        .frame(width: 34)
                    Text(reason.text)
                        .font(.hearts(.title3))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func errorCard(_ text: String) -> some View {
        DarkCard(title: "Can't connect") {
            Text(text)
                .font(.hearts(.title3))
            Button("Try again") {
                Task { await store.refresh(force: true) }
            }
            .font(.hearts(.title3, .semibold))
            .buttonStyle(HeartsButtonStyle())
        }
    }

    private var emergencyNote: some View {
        HStack(spacing: 12) {
            Image(systemName: "phone.fill")
                .font(.hearts(.title2))
            Text("Chest pain, fainting, or can't breathe? Call 911.")
                .font(.hearts(.title3, .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.red)
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(Color.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 24))
    }

    private var todayString: String {
        MorningBriefing.localDayString(Date())
    }
}

// How full the heart is: the twin's risk points out of 8 (always show a little)
func heartFill(points: Int) -> Double {
    min(max(Double(points) / 8, 0.12), 1)
}

// Color for the heart: green (low) -> yellow -> orange -> red (high)
func heartColor(points: Int) -> Color {
    switch points {
    case ..<2: return .green
    case 2: return Color(red: 0.65, green: 0.85, blue: 0.2)
    case 3...4: return .yellow
    case 5: return .orange
    default: return .red
    }
}

// The big heart on the Today screen. It fills up like liquid and changes color
// as the risk goes up, and it beats faster on riskier days.
struct FillingHeart: View {
    let fill: Double            // 0 to 1
    let color: Color
    var paused = false
    var beatsPerMinute: Double = 60
    var size: CGFloat = 180

    @State private var shownFill = 0.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: paused)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                // Empty heart
                Image(systemName: "heart.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(color.opacity(0.15))

                // The "liquid", cut into a heart shape
                LiquidShape(level: shownFill, phase: time * 2.2)
                    .fill(LinearGradient(colors: [color, color.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                    .mask {
                        Image(systemName: "heart.fill")
                            .resizable()
                            .scaledToFit()
                    }

                // Outline
                Image(systemName: "heart")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(color)
            }
            .frame(width: size, height: size)
            .scaleEffect(heartbeat(time))
            .shadow(color: color.opacity(0.45), radius: 22)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.6)) { shownFill = fill }
        }
        .onChange(of: fill) { _, newValue in
            withAnimation(.easeInOut(duration: 1.2)) { shownFill = newValue }
        }
        .accessibilityElement()
        .accessibilityLabel("Heart risk \(Int(fill * 100)) percent full")
    }

    // "lub-dub": two quick bumps each beat
    private func heartbeat(_ time: Double) -> CGFloat {
        let period = 60 / beatsPerMinute
        let phase = time.truncatingRemainder(dividingBy: period) / period
        let lub = 0.05 * exp(-pow((phase - 0.08) / 0.045, 2))
        let dub = 0.03 * exp(-pow((phase - 0.26) / 0.045, 2))
        return 1 + lub + dub
    }
}

// A wavy "water line" filled to the bottom
struct LiquidShape: Shape {
    var level: Double   // 0 = empty, 1 = full
    var phase: Double

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let waterY = rect.height * (1 - level)
        let waveHeight = level > 0.97 ? 0 : rect.height * 0.035
        path.move(to: CGPoint(x: 0, y: rect.height))
        for x in stride(from: 0, through: rect.width, by: 2) {
            let y = waterY + sin(x / rect.width * .pi * 3 + phase) * waveHeight
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.closeSubpath()
        return path
    }
}

// Color scale under the heart: green to red with a little heart showing where today is
struct HeartScale: View {
    let fill: Double

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: [.green, Color(red: 0.65, green: 0.85, blue: 0.2), .yellow, .orange, .red],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(height: 12)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(.white)
                        .shadow(radius: 3)
                        .offset(x: max(0, min(geo.size.width - 26, geo.size.width * fill - 13)))
                }
                .frame(height: 30)
            }
            .frame(height: 30)
            HStack {
                Text("Low")
                Spacer()
                Text("Medium")
                Spacer()
                Text("High")
            }
            .font(.hearts(.subheadline, .semibold))
            .foregroundStyle(.secondary)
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
                                .font(.hearts(.caption, .semibold))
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
                    .font(.hearts(.title3))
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
