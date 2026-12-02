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
                    .font(.hearts(.title2, .semibold))
                    .frame(width: 52, height: 52)
                    .background(.white.opacity(0.22), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.hearts(.title2, .bold))
                        if let subtitle {
                        Text(subtitle)
                            .font(.hearts(.body))
                            .opacity(0.9)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.hearts(.title3, .bold))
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
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.impact, trigger: taps)
    }
}

// Short tour the first time a patient opens the app (3 pages, big text)
struct WelcomeTourView: View {
    let onDone: () -> Void
    @State private var page = 0

    private let pages = [
        ("logo", heartsBlueBright, "Welcome",
         "Your heart and environment helper. HEARTS watches the air and weather around you and tells you what it means for your heart."),
        ("sun.max.fill", Color.orange, "See how today is for you",
         "The Heart Check card tells you if today looks good, if you should take it easy, or if you should be careful."),
        ("heart.text.square.fill", Color.red, "Ask HEARTS anything",
         "Tap the HEARTS logo in the middle of the bottom bar to chat. HEARTS answers using heart failure guidelines, the air and weather around you, and your last week."),
        ("leaf.fill", Color.green, "Your exposome",
         "Air, smog, heat, cold, humidity, pollen, and weather alerts. HEARTS watches all of them together for you."),
        ("bell.badge.fill", heartsRed, "Alerts and your profile",
         "Turn on notifications in Settings to hear about bad air and heat. Tap the circle in the top right to add your own profile.")
    ]

    var body: some View {
        VStack(spacing: 24) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    let item = pages[index]
                    VStack(spacing: 24) {
                        Spacer()
                        if item.0 == "logo" {
                            // The official HEARTS logo
                            Image("HeartsLogo")
                                .resizable()
                                .scaledToFit()
                                .foregroundStyle(.white)
                                .frame(maxWidth: 340, maxHeight: 340)
                        } else {
                            Image(systemName: item.0)
                                .font(.system(size: 90))
                                .foregroundStyle(item.1)
                                .symbolEffect(.bounce, options: .repeat(.periodic(delay: 2)))
                                .padding(36)
                                .background(cardColor, in: Circle())
                        }
                        Text(item.2)
                            .font(.hearts(.largeTitle, .heavy))
                                    .multilineTextAlignment(.center)
                        Text(item.3)
                            .font(.hearts(.title2))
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
                      colors: [heartsRed, Color(red: 0.75, green: 0.1, blue: 0.25)]) {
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
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}
