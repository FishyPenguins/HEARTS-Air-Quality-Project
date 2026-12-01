import SwiftUI

// First thing the app shows: a short welcome tour the first time, then the patient app.
// (Doctors and nurses use the clinician website instead of the app.)
struct RootView: View {
    @AppStorage("seenWelcomeTour") private var seenTour = false

    var body: some View {
        if seenTour {
            PatientHomeView()
        } else {
            WelcomeTourView { seenTour = true }
        }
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
         "The Heart Check card tells you if today looks good, if you should take it easy, or if you should be careful."),
        ("heart.text.square.fill", Color.red, "Ask HEARTS anything",
         "Tap the heart to chat. HEARTS answers using heart failure guidelines, the air and weather around you, and your last week."),
        ("leaf.fill", Color.green, "Your exposome",
         "Air, heat, cold, humidity, noise, light, green space, and pollen. HEARTS watches all of them together for you."),
        ("bell.badge.fill", Color.pink, "Alerts and your profile",
         "Turn on notifications in Settings to hear about bad air and heat. Tap the circle in the top right to add your own profile.")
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
