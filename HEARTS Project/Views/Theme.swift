import SwiftUI
import CoreText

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
                    .font(.hearts(.title2, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                if showsArrow {
                    Image(systemName: "chevron.right")
                        .font(.hearts(.headline, .bold))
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
                    .font(.hearts(size: 40, .black))
                Text(subtitle)
                    .font(.hearts(.title3))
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
            .buttonStyle(PressableStyle())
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
            .buttonStyle(PressableStyle())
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

// MARK: - HEARTS style (our own look, so it doesn't feel like a stock Apple app)

// Our main color: a warm "heart" red
let heartsRed = Color(red: 1.0, green: 0.32, blue: 0.40)

// The blue from the official HEARTS logo, and a brighter version that shows up on black
let heartsBlue = Color(red: 0, green: 74 / 255, blue: 173 / 255)
let heartsBlueBright = Color(red: 64 / 255, green: 140 / 255, blue: 1)

// The official logo (heart + leaf). Both are "template" images, so we can color them.
//   HeartsMark = just the heart and leaf
//   HeartsLogo = heart, leaf, "HEARTS", and the full name
struct HeartsMark: View {
    var color: Color = heartsBlueBright

    var body: some View {
        Image("HeartsMark")
            .resizable()
            .scaledToFit()
            .foregroundStyle(color)
            .accessibilityLabel("HEARTS")
    }
}

// Our font is Nunito (free Google font, OFL license - see Fonts/Nunito-OFL.txt).
// It's rounded and easy to read for older eyes. Loaded in HEARTS_APP.swift.
enum HeartsFont {
    static func register() {
        for name in ["Nunito-Regular", "Nunito-SemiBold", "Nunito-Bold", "Nunito-ExtraBold", "Nunito-Black"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    static func name(for weight: Font.Weight) -> String {
        switch weight {
        case .black: return "Nunito-Black"
        case .heavy: return "Nunito-ExtraBold"
        case .bold: return "Nunito-Bold"
        case .semibold, .medium: return "Nunito-SemiBold"
        default: return "Nunito-Regular"
        }
    }

    // Same sizes as Apple's text styles, so Dynamic Type (bigger text) still works
    static func size(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline, .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        default: return 17
        }
    }
}

extension Font {
    // .font(.hearts(.title3, .bold))
    static func hearts(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        let realWeight = (style == .headline && weight == .regular) ? .bold : weight
        return .custom(HeartsFont.name(for: realWeight), size: HeartsFont.size(for: style), relativeTo: style)
    }

    // .font(.hearts(size: 52, .bold))
    static func hearts(size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(HeartsFont.name(for: weight), size: size)
    }
}

// Big filled button (used instead of Apple's glass buttons)
struct HeartsButtonStyle: ButtonStyle {
    var color: Color = heartsRed

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.hearts(.title3, .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// Cards and rows shrink a tiny bit when pressed so you know you tapped them
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// Our own on/off switch: a pill with a little heart that slides over
struct HeartsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(duration: 0.3)) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: 14) {
                configuration.label
                Spacer(minLength: 8)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(configuration.isOn ? heartsRed : Color(white: 0.25))
                        .frame(width: 62, height: 34)
                    Circle()
                        .fill(.white)
                        .frame(width: 28, height: 28)
                        .overlay {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(configuration.isOn ? heartsRed : Color(white: 0.7))
                        }
                        .padding(3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: configuration.isOn)
    }
}

// Title + Done button across the top of our sheets (instead of Apple's navigation bar)
struct SheetHeader: View {
    let title: String
    var leftTitle: String? = nil
    var leftAction: (() -> Void)? = nil
    let done: () -> Void

    var body: some View {
        HStack {
            if let leftTitle, let leftAction {
                Button(leftTitle, action: leftAction)
                    .font(.hearts(.headline))
                    .foregroundStyle(heartsRed)
                    .buttonStyle(PressableStyle())
            }
            Text(title)
                .font(.hearts(size: 32, .black))
            Spacer()
            Button(action: done) {
                Text("Done")
                    .font(.hearts(.headline))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(heartsRed, in: Capsule())
            }
            .buttonStyle(PressableStyle())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }
}

// One row in a settings card: colored icon, title, little explanation, and whatever goes on the right
struct SettingsRow<Trailing: View>: View {
    let icon: String
    var color: Color = heartsRed
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.hearts(.title3, .bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.hearts(.subheadline))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 6)
    }
}
