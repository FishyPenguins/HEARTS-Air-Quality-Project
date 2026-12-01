import SwiftUI
import Charts

// "My Week": the patient's last 7 days in plain words.
//   - a dot for each day (green = good air, red = bad)
//   - a short summary (best day, worst day, hottest day)
//   - charts for the air and the temperature
//   - weight tracking (fast weight gain is a warning sign for heart failure)
//   - one card per day
struct MyWeekView: View {
    let store: PatientStore
    let actions: HeaderActions

    @State private var showWeight = false

    private var days: [TwinDay] { store.twin?.days ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(title: "My Week",
                             subtitle: weekRange,
                             patientName: store.twin?.patient.name,
                             actions: actions)

                if days.isEmpty {
                    DarkCard(title: "No days yet") {
                        Text("HEARTS saves the air and weather each day you open the app. Check back tomorrow.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    dotsCard
                    summaryCard
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 14) {
                            airChart
                            tempChart
                        }
                        .frame(minWidth: 760)
                        VStack(spacing: 14) {
                            airChart
                            tempChart
                        }
                    }
                }

                weightCard

                if !days.isEmpty {
                    Text("Day by day")
                        .font(.title2.weight(.bold))
                        .fontDesign(.rounded)
                        .padding(.top, 6)
                    ForEach(days.reversed()) { day in
                        dayRow(day)
                    }
                }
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

    private var weekRange: String {
        guard let first = days.first, let last = days.last else { return "Your last 7 days" }
        return first.shortDate + " – " + last.shortDate
    }

    // MARK: A dot for each day

    private var dotsCard: some View {
        DarkCard(title: "This Week") {
            HStack(spacing: 0) {
                ForEach(days) { day in
                    VStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .stroke(dayColor(day).opacity(0.25), lineWidth: 8)
                            Circle()
                                .trim(from: 0, to: dayFill(day))
                                .stroke(dayColor(day), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Image(systemName: dayIcon(day))
                                .font(.headline)
                                .foregroundStyle(dayColor(day))
                        }
                        .frame(width: 46, height: 46)
                        Text(day.fullName == "Today" ? "Today" : day.shortName)
                            .font(.subheadline.weight(day.fullName == "Today" ? .heavy : .semibold))
                            .foregroundStyle(day.fullName == "Today" ? .pink : .white)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 16) {
                legendDot(.green, "Good")
                legendDot(.yellow, "Okay")
                legendDot(.orange, "Bad for you")
                legendDot(.red, "Unhealthy")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(text)
        }
    }

    private func dayColor(_ day: TwinDay) -> Color {
        day.aqi.map { aqiColor($0) } ?? .gray
    }

    private func dayFill(_ day: TwinDay) -> Double {
        guard let aqi = day.aqi else { return 0 }
        return min(max(aqi / 200, 0.08), 1)
    }

    private func dayIcon(_ day: TwinDay) -> String {
        if let heat = day.heatIndex, heat >= 90 { return "sun.max.fill" }
        if let low = day.tempLow, low <= 32 { return "snowflake" }
        if let aqi = day.aqi, aqi > 100 { return "aqi.high" }
        return "checkmark"
    }

    // MARK: Summary

    private var summaryCard: some View {
        let withAir = days.filter { $0.aqi != nil }
        let goodDays = withAir.filter { ($0.aqi ?? 0) <= 100 }.count
        let best = withAir.min { ($0.aqi ?? 0) < ($1.aqi ?? 0) }
        let worst = withAir.max { ($0.aqi ?? 0) < ($1.aqi ?? 0) }
        let hottest = days.filter { $0.tempHigh != nil }.max { ($0.tempHigh ?? 0) < ($1.tempHigh ?? 0) }
        let coldest = days.filter { $0.tempLow != nil }.min { ($0.tempLow ?? 0) < ($1.tempLow ?? 0) }

        return DarkCard(title: "Week Summary") {
            Text(summarySentence(goodDays: goodDays, total: withAir.count))
                .font(.title3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
            if let best, let aqi = best.aqi {
                summaryRow("hand.thumbsup.fill", .green, "Best air", best.fullName + " · AQI \(Int(aqi))")
            }
            if let worst, let aqi = worst.aqi, aqi > 50 {
                summaryRow("aqi.high", aqiColor(aqi), "Worst air", worst.fullName + " · AQI \(Int(aqi))")
            }
            if let hottest, let high = hottest.tempHigh {
                summaryRow("sun.max.fill", .orange, "Warmest", hottest.fullName + " · \(Int(high.rounded()))°F")
            }
            if let coldest, let low = coldest.tempLow {
                summaryRow("snowflake", .cyan, "Coldest night", coldest.fullName + " · \(Int(low.rounded()))°F")
            }
        }
    }

    private func summarySentence(goodDays: Int, total: Int) -> String {
        if total == 0 { return "No air readings yet this week." }
        if goodDays == total { return "Great week! The air was okay for your heart every day." }
        let badDays = total - goodDays
        return "The air was okay on \(goodDays) of \(total) days. \(badDays) \(badDays == 1 ? "day was" : "days were") bad for your heart, and the effects can last a few days."
    }

    private func summaryRow(_ icon: String, _ color: Color, _ title: String, _ value: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 34)
            Text(title)
                .font(.title3)
            Spacer()
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(color)
        }
    }

    // MARK: Charts

    private var airChart: some View {
        DarkCard(title: "Air Quality") {
            Chart {
                ForEach(days) { day in
                    BarMark(x: .value("Day", day.shortName), y: .value("AQI", day.aqi ?? 0))
                        .foregroundStyle(aqiColor(day.aqi ?? 0).gradient)
                        .cornerRadius(6)
                }
                RuleMark(y: .value("Limit", 100))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Bad for you above this line")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
            }
            .chartXAxis {
                AxisMarks { _ in AxisValueLabel().font(.subheadline.weight(.semibold)) }
            }
            .frame(height: 200)
        }
    }

    private var tempChart: some View {
        DarkCard(title: "Temperature") {
            Chart {
                ForEach(days) { day in
                    if let high = day.tempHigh {
                        LineMark(x: .value("Day", day.shortName), y: .value("°F", high), series: .value("Kind", "High"))
                            .foregroundStyle(.orange)
                            .symbol(.circle)
                            .interpolationMethod(.catmullRom)
                    }
                    if let low = day.tempLow {
                        LineMark(x: .value("Day", day.shortName), y: .value("°F", low), series: .value("Kind", "Low"))
                            .foregroundStyle(.cyan)
                            .symbol(.circle)
                            .interpolationMethod(.catmullRom)
                    }
                }
            }
            .chartXAxis {
                AxisMarks { _ in AxisValueLabel().font(.subheadline.weight(.semibold)) }
            }
            .frame(height: 200)
            HStack(spacing: 16) {
                legendDot(.orange, "Daytime high")
                legendDot(.cyan, "Nighttime low")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: Weight

    private var weightCard: some View {
        let weights = store.weights
        let gain = weights.count >= 2 ? (weights.last!.pounds - weights.map(\.pounds).min()!) : 0

        return DarkCard(title: "Weight") {
            Text("Weigh yourself every morning, after using the bathroom and before breakfast. Gaining 2–3 pounds in a day or 5 pounds in a week can mean fluid is building up.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if weights.count >= 2 {
                Chart(weights) { weight in
                    LineMark(x: .value("Day", weight.shortName), y: .value("Pounds", weight.pounds))
                        .foregroundStyle(.purple)
                        .symbol(.circle)
                    AreaMark(x: .value("Day", weight.shortName), y: .value("Pounds", weight.pounds))
                        .foregroundStyle(.purple.opacity(0.15).gradient)
                }
                .chartYScale(domain: (weights.map(\.pounds).min()! - 5)...(weights.map(\.pounds).max()! + 5))
                .frame(height: 160)
            }

            if gain >= 5 || (weights.count >= 2 && weights.last!.pounds - weights[weights.count - 2].pounds >= 3) {
                Label("Your weight went up fast. Please call your care team.", systemImage: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.red)
            } else if let last = weights.last {
                Text("Last weigh-in: \(Int(last.pounds.rounded())) lb")
                    .font(.title3.weight(.semibold))
            }

            Button {
                showWeight = true
            } label: {
                Label("Add today's weight", systemImage: "plus.circle.fill")
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(.glassProminent)
            .tint(.purple)
        }
    }

    // MARK: Day rows

    private func dayRow(_ day: TwinDay) -> some View {
        HStack(spacing: 16) {
            Circle()
                .fill(dayColor(day).gradient)
                .frame(width: 48, height: 48)
                .overlay {
                    Image(systemName: dayIcon(day))
                        .font(.headline)
                        .foregroundStyle(.black.opacity(0.7))
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(day.fullName)
                    .font(.title2.weight(.semibold))
                    .fontDesign(.rounded)
                Text(summary(day))
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(cardColor, in: RoundedRectangle(cornerRadius: 24))
    }

    private func summary(_ day: TwinDay) -> String {
        var parts: [String] = []
        if let aqi = day.aqi { parts.append("Air: " + airWords(aqi)) }
        if let high = day.tempHigh { parts.append("High \(Int(high.rounded()))°F") }
        if let low = day.tempLow { parts.append("Low \(Int(low.rounded()))°F") }
        return parts.isEmpty ? "No reading yet" : parts.joined(separator: " · ")
    }
}

// Small sheet to type in today's weight
struct WeightEntrySheet: View {
    let store: PatientStore
    @Environment(\.dismiss) private var dismiss
    @State private var pounds = ""
    @State private var saving = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(systemName: "scalemass.fill")
                    .font(.system(size: 60))
                    .foregroundStyle(.purple)
                    .padding(.top, 20)
                Text("Today's weight")
                    .font(.largeTitle.weight(.bold))
                    .fontDesign(.rounded)
                HStack(alignment: .firstTextBaseline) {
                    TextField("0", text: $pounds)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 64, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .frame(width: 200)
                        .focused($focused)
                    Text("lb")
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Button {
                    guard let value = Double(pounds) else { return }
                    saving = true
                    Task {
                        await store.saveWeight(value)
                        dismiss()
                    }
                } label: {
                    Text(saving ? "Saving..." : "Save")
                        .font(.title2.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 60)
                }
                .buttonStyle(.glassProminent)
                .tint(.purple)
                .disabled(Double(pounds) == nil || saving)
                Spacer()
            }
            .padding(24)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}

extension TwinDay {
    // "Nov 24"
    var shortDate: String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: day) else { return day }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}
