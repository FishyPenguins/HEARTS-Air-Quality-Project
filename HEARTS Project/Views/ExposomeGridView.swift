import SwiftUI

// "Your exposome today" on the patient home screen.
// The exposome = everything in the environment around you that can affect your heart:
// air pollution, heat, cold, humidity, noise, light at night, green space, and pollen.
// HEARTS looks at all of them together, not just one at a time.
struct ExposomeGridView: View {
    let statuses: [ExposomeFactor: ExposomeStatus]
    var showsHeader = true

    @State private var picked: ExposomeFactor?

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsHeader {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your exposome today")
                        .font(.title2.weight(.bold))
                        .fontDesign(.rounded)
                    Text("Everything around you that can affect your heart. Tap one to learn more.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(ExposomeFactor.allCases) { factor in
                    Button {
                        picked = factor
                    } label: {
                        tile(factor)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26))
        .sheet(item: $picked) { factor in
            FactorInfoSheet(factor: factor, status: statuses[factor] ?? .loading)
                .presentationDetents([.medium, .large])
        }
    }

    private func tile(_ factor: ExposomeFactor) -> some View {
        let status = statuses[factor] ?? .loading
        let rating = ExposomeRating(factor: factor, status: status)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: factor.symbolName)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(factor.color)
                    .frame(width: 44, height: 44)
                    .background(factor.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                Spacer()
                Circle()
                    .fill(rating.color)
                    .frame(width: 14, height: 14)
            }
            Text(factor.shortName)
                .font(.headline)
            if case .loading = status {
                ProgressView()
            } else {
                Text(rating.value)
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(rating.word)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(rating.color)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 20))
    }
}

// Plain-word rating for one factor: "Good", "Watch out", "Bad for your heart"
struct ExposomeRating {
    let value: String
    let word: String
    let color: Color
    let level: Int   // -1 = no data, 0 = good, 1 = watch out, 2 = bad

    init(factor: ExposomeFactor, status: ExposomeStatus) {
        guard case .available(let reading) = status else {
            value = "—"
            if case .loading = status { word = "Loading..." } else { word = "Not available right now" }
            color = .gray
            level = -1
            return
        }
        value = reading.displayValue
        let v = reading.numericValue

        // Simple cutoffs (EPA AQI bands, NWS heat index, WHO noise). Yale can tune these.
        var level = 0
        switch factor {
        case .aqi: level = v <= 50 ? 0 : v <= 100 ? 1 : 2
        case .pm25: level = v <= 12 ? 0 : v <= 35 ? 1 : 2
        case .temperature: level = (v <= 32 || v >= 90) ? 2 : (v <= 45 || v >= 85) ? 1 : 0
        case .heatIndex: level = v < 90 ? 0 : v < 103 ? 1 : 2
        case .humidity: level = (v >= 30 && v <= 60) ? 0 : 1
        case .ambientNoise: level = v < 55 ? 0 : v < 70 ? 1 : 2
        case .lightPollution: level = v <= 4 ? 0 : v <= 6 ? 1 : 2 // Bortle: higher = brighter sky
        case .greenSpace: level = v >= 30 ? 0 : v >= 10 ? 1 : 2
        case .pollen: level = v < 20 ? 0 : v < 100 ? 1 : 2
        case .ozone: level = v <= 100 ? 0 : v <= 140 ? 1 : 2 // WHO 100, EPA limit ~137 µg/m³
        case .weatherAlerts: level = v == 0 ? 0 : 2
        }

        self.level = level
        switch level {
        case 0:
            word = factor == .greenSpace ? "Lots of green nearby" : factor == .weatherAlerts ? "No warnings" : "Good"
            color = .green
        case 1:
            word = "Watch out"
            color = .orange
        default:
            word = factor == .greenSpace ? "Little green nearby" : factor == .weatherAlerts ? "Warning in your area" : "Bad for your heart"
            color = .red
        }
    }
}

// Shown when a patient taps a tile
private struct FactorInfoSheet: View {
    let factor: ExposomeFactor
    let status: ExposomeStatus

    var body: some View {
        let rating = ExposomeRating(factor: factor, status: status)

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: factor.symbolName)
                    .font(.largeTitle)
                    .foregroundStyle(factor.color)
                VStack(alignment: .leading) {
                    Text(factor.shortName)
                        .font(.title.weight(.bold))
                    Text(rating.value + " · " + rating.word)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(rating.color)
                }
            }
            if case .available(let reading) = status, let detail = reading.detail {
                Label(detail, systemImage: "info.circle.fill")
                    .font(.title3.weight(.semibold))
            }
            Text(factor.factorDescription)
                .font(.title3)
            Text(whyItMatters)
                .font(.title3)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(24)
    }

    // Why each part of the exposome matters for heart failure
    private var whyItMatters: String {
        switch factor {
        case .aqi, .pm25:
            return "Dirty air makes the heart work harder. Bad air days are linked to more heart failure hospital visits in the days after."
        case .temperature:
            return "Very cold weather tightens blood vessels and strains the heart, sometimes a few days later."
        case .heatIndex:
            return "Heat makes the heart pump harder to cool you down. Water pills can make heat even harder on the body."
        case .humidity:
            return "Humid air makes heat feel worse. Very dry air can bother breathing."
        case .ambientNoise:
            return "Loud noise for a long time, like traffic, can raise stress and blood pressure and hurt sleep."
        case .lightPollution:
            return "Bright light at night can disturb sleep, and poor sleep is hard on the heart."
        case .greenSpace:
            return "Parks and trees nearby give cleaner, cooler places to walk and rest."
        case .pollen:
            return "High pollen can make breathing harder, which adds strain for people with heart failure."
        case .ozone:
            return "Ozone smog irritates the lungs and is worst on hot, sunny afternoons. Plan outdoor time for the morning."
        case .weatherAlerts:
            return "When the National Weather Service warns about heat, cold, or bad air, people with heart failure should take it seriously."
        }
    }
}
