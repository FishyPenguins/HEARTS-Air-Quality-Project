import SwiftUI
import Charts

// "My week" for patients: a simple chart on top, then one big card per day in plain words.
// (The caregiver view has the full twin charts.)
struct MyWeekView: View {
    let days: [TwinDay]
    var showsDone = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if days.isEmpty {
                        Text("No days saved yet.")
                            .font(.title3)
                    } else {
                        chartCard
                    }

                    ForEach(days.reversed()) { day in
                        dayCard(day)
                    }

                    Text("The color shows the air each day. Green is good, yellow is okay, orange and red are bad for your heart.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
            }
            .background(RiskBackground(level: "low"))
            .navigationTitle("My week")
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }
                            .font(.title3.weight(.semibold))
                    }
                }
            }
        }
    }

    // Bars for the air each day, colored like the EPA scale
    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Air this week")
                .font(.title2.weight(.bold))
                .fontDesign(.rounded)
            Chart(days) { day in
                BarMark(
                    x: .value("Day", day.day),
                    y: .value("AQI", day.aqi ?? 0)
                )
                .foregroundStyle(aqiColor(day.aqi ?? 0).gradient)
                .cornerRadius(8)
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                // Show "Mon", "Tue"... instead of the full date
                AxisMarks { value in
                    AxisValueLabel {
                        if let date = value.as(String.self), let day = days.first(where: { $0.day == date }) {
                            Text(day.shortName)
                                .font(.headline)
                        }
                    }
                }
            }
            .frame(height: 160)
        }
        .padding(20)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26))
    }

    private func dayCard(_ day: TwinDay) -> some View {
        HStack(spacing: 16) {
            Circle()
                .fill((day.aqi.map { aqiColor($0) } ?? .gray.opacity(0.3)).gradient)
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: "wind")
                        .font(.headline)
                        .foregroundStyle(.white)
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
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
    }

    private func summary(_ day: TwinDay) -> String {
        var parts: [String] = []
        if let aqi = day.aqi { parts.append("Air: " + airWords(aqi)) }
        if let high = day.tempHigh { parts.append("High \(Int(high.rounded()))°F") }
        if let low = day.tempLow, low <= 32 { parts.append("Freezing at night") }
        return parts.isEmpty ? "No reading yet" : parts.joined(separator: " · ")
    }
}
