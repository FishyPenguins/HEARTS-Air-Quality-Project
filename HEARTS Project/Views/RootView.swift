import SwiftUI

// Picks which version of the app to show.
// Patients get the simple screen, caregivers get the detailed one.
// The choice is saved, and can be changed in Settings.
struct RootView: View {
    @AppStorage("appRole") private var role = ""
    @AppStorage("seenWelcomeTour") private var seenTour = false

    var body: some View {
        switch role {
        case "patient":
            if seenTour {
                PatientHomeView()
            } else {
                WelcomeTourView { seenTour = true }
            }
        case "caregiver":
            CaregiverHomeView()
        default:
            RoleChooserView()
        }
    }
}

// First screen the very first time the app opens
struct RoleChooserView: View {
    @AppStorage("appRole") private var role = ""

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "heart.fill")
                .font(.system(size: 80))
                .foregroundStyle(LinearGradient(colors: [.red, .pink], startPoint: .top, endPoint: .bottom))
                .symbolEffect(.pulse, options: .repeating)
                .padding(28)
                .glassEffect(.regular, in: Circle())
            Text("Welcome to HEARTS")
                .font(.largeTitle.weight(.heavy))
                .fontDesign(.rounded)
            Text("Air quality and weather help for people with heart failure.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Text("Who is using the app?")
                .font(.title2.weight(.semibold))
            BigButton(title: "I'm a patient", subtitle: "See how today is for you",
                      icon: "person.fill", colors: [.blue, .indigo]) {
                role = "patient"
            }
            BigButton(title: "I'm a caregiver", subtitle: "Watch over your patients",
                      icon: "stethoscope", colors: [.teal, .green]) {
                role = "caregiver"
            }
            Text("You can change this later in Settings.")
                .font(.body)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RiskBackground(level: "low"))
    }
}

// Large, easy-to-tap button used on the patient screens
struct BigButton: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    var colors: [Color] = [.blue, .indigo]
    let action: () -> Void

    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.title2.weight(.semibold))
                    .frame(width: 52, height: 52)
                    .background(.white.opacity(0.22), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title2.weight(.bold))
                        .fontDesign(.rounded)
                    if let subtitle {
                        Text(subtitle)
                            .font(.body)
                            .opacity(0.9)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.title3.weight(.bold))
                    .opacity(0.8)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: (colors.first ?? .blue).opacity(0.3), radius: 10, y: 5)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact, trigger: taps)
    }
}

// Short tour the first time a patient opens the app (3 pages, big text)
struct WelcomeTourView: View {
    let onDone: () -> Void
    @State private var page = 0

    private let pages = [
        ("sun.max.fill", Color.orange, "See how today is for you",
         "One big card tells you if today looks good, if you should take it easy, or if you should be careful."),
        ("heart.text.square.fill", Color.red, "Ask HEARTS anything",
         "Tap the heart to chat. HEARTS answers using heart failure guidelines, the air and weather around you, and your last week."),
        ("leaf.fill", Color.green, "Your exposome",
         "Air, heat, cold, humidity, noise, light, green space, and pollen. HEARTS watches all of them together for you.")
    ]

    var body: some View {
        VStack(spacing: 24) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    let item = pages[index]
                    VStack(spacing: 24) {
                        Spacer()
                        Image(systemName: item.0)
                            .font(.system(size: 90))
                            .foregroundStyle(item.1)
                            .symbolEffect(.bounce, options: .repeat(.periodic(delay: 2)))
                            .padding(36)
                            .glassEffect(.regular, in: Circle())
                        Text(item.2)
                            .font(.largeTitle.weight(.heavy))
                            .fontDesign(.rounded)
                            .multilineTextAlignment(.center)
                        Text(item.3)
                            .font(.title2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding(32)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            BigButton(title: page == pages.count - 1 ? "Let's start" : "Next",
                      icon: page == pages.count - 1 ? "checkmark" : "arrow.right",
                      colors: [.red, .pink]) {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    onDone()
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
        .background(RiskBackground(level: "low"))
    }
}
