import SwiftUI

// Shared colors and small pieces so every screen looks the same.

// Soft moving-color background, tinted by the risk level
struct RiskBackground: View {
    var level: String = "low"

    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.6, 0.45], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1]
            ],
            colors: colors
        )
        .ignoresSafeArea()
    }

    private var colors: [Color] {
        let main = riskColor(level)
        return [
            main.opacity(0.35), .white, Color.blue.opacity(0.15),
            Color.white, main.opacity(0.18), Color.white,
            Color.blue.opacity(0.12), main.opacity(0.25), .white
        ]
    }
}

// Same colors everywhere for low / medium / high
func riskColor(_ level: String) -> Color {
    switch level {
    case "high": return .red
    case "medium": return .orange
    default: return .green
    }
}

// Two-color fill for the big risk card
func riskGradient(_ level: String) -> LinearGradient {
    let colors: [Color]
    switch level {
    case "high": colors = [Color(red: 0.86, green: 0.15, blue: 0.2), Color(red: 0.62, green: 0.07, blue: 0.25)]
    case "medium": colors = [Color(red: 0.98, green: 0.55, blue: 0.1), Color(red: 0.88, green: 0.3, blue: 0.12)]
    default: colors = [Color(red: 0.13, green: 0.7, blue: 0.45), Color(red: 0.05, green: 0.5, blue: 0.5)]
    }
    return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
}

// Picks an icon for a twin reason based on what it talks about
func reasonIcon(_ text: String) -> String {
    let lower = text.lowercased()
    if lower.contains("water pill") { return "pills.fill" }
    if lower.contains("hot") || lower.contains("heat") { return "sun.max.fill" }
    if lower.contains("cold") || lower.contains("got down") { return "snowflake" }
    if lower.contains("aqi") || lower.contains("air") { return "aqi.medium" }
    if lower.contains("hospital") { return "cross.case.fill" }
    if lower.contains("75 or older") { return "person.fill" }
    return "heart.fill"
}

// Circle with the patient's initials
struct InitialsAvatar: View {
    let name: String
    var color: Color = .blue
    var size: CGFloat = 48

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: Circle())
    }

    private var initials: String {
        let words = name.split(separator: "(").first?.split(separator: " ") ?? []
        return words.prefix(2).compactMap { $0.first.map(String.init) }.joined()
    }
}

extension TwinPatient {
    // "Margaret Lewis (Bridgeport)" -> "Margaret"
    var firstName: String {
        String(name.split(separator: " ").first ?? "")
    }

    // "Margaret Lewis (Bridgeport)" -> "Bridgeport"
    var town: String? {
        guard let start = name.firstIndex(of: "("), let end = name.firstIndex(of: ")") else { return nil }
        return String(name[name.index(after: start)..<end])
    }
}
