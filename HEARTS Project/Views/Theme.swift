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

    @Environment(\.colorScheme) private var colorScheme

    private var colors: [Color] {
        let main = riskColor(level)
        if colorScheme == .dark {
            return [
                main.opacity(0.25), .black, Color.blue.opacity(0.12),
                .black, main.opacity(0.1), .black,
                Color.blue.opacity(0.08), main.opacity(0.15), .black
            ]
        }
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

    // "Margaret Lewis (Bridgeport)" -> "Bridgeport" (or the town they typed in their profile)
    var town: String? {
        if let townName, !townName.isEmpty { return townName }
        guard let start = name.firstIndex(of: "("), let end = name.firstIndex(of: ")") else { return nil }
        return String(name[name.index(after: start)..<end])
    }
}

// MARK: - Dark "Fitness style" pieces used on the patient screens

// Dark gray card color (same idea as the Apple Fitness cards)
let cardColor = Color(white: 0.11)

// A rounded dark card with a big title and an optional little arrow in the corner
struct DarkCard<Content: View>: View {
    let title: String
    var showsArrow = false
    var minHeight: CGFloat = 0
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.title2.weight(.bold))
                    .fontDesign(.rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                if showsArrow {
                    Image(systemName: "chevron.right")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(Color(white: 0.22), in: Circle())
                }
            }
            content
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .background(cardColor, in: RoundedRectangle(cornerRadius: 28))
    }
}

// Big "Today" title on the left, profile + settings buttons on the right
struct ScreenHeader: View {
    let title: String
    let subtitle: String
    var patientName: String?
    let actions: HeaderActions

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                Text(subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: actions.openSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Color(white: 0.18), in: Circle())
            }
            .accessibilityLabel("Settings")
            Button(action: actions.openProfile) {
                Group {
                    if let patientName {
                        InitialsAvatar(name: patientName, color: .gray, size: 56)
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(.white, Color(white: 0.3))
                    }
                }
                .overlay(Circle().stroke(Color(white: 0.3), lineWidth: 3))
            }
            .accessibilityLabel("Profile")
        }
        .foregroundStyle(.white)
    }
}

// What the two buttons in the top right do (PatientHomeView opens the sheets)
struct HeaderActions {
    var openProfile: () -> Void = {}
    var openSettings: () -> Void = {}
}
