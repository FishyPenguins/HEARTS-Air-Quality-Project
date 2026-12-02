import SwiftUI
import AVFoundation

// Settings (the gear in the top right). Built with our own HEARTS cards and switches
// instead of Apple's standard settings list.
//   notifications, voice mode, bigger text, demo tools
struct SettingsView: View {
    // Notifications
    @AppStorage("notificationsOn") private var notificationsOn = false
    @AppStorage("notifyAir") private var notifyAir = true
    @AppStorage("notifyHeat") private var notifyHeat = true
    @AppStorage("notifyRisk") private var notifyRisk = true
    @AppStorage("morningReminder") private var morningReminder = true
    @AppStorage("reminderHour") private var reminderHour = 8
    @AppStorage("reminderMinute") private var reminderMinute = 0

    // Voice mode
    @AppStorage("voiceMode") private var voiceMode = false
    @AppStorage("voiceId") private var voiceId = ""
    @AppStorage("voiceSpeed") private var voiceSpeed = 0.85

    // Display
    @AppStorage("biggerText") private var biggerText = false
    @AppStorage("seenWelcomeTour") private var seenTour = true

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var permissionDenied = false
    @State private var testSent = false
    @State private var resetDone = false
    private let client = TwinClient()
    private let voice = VoiceReader.shared

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Settings") {
                voice.stop()
                dismiss()
            }

            ScrollView {
                VStack(spacing: 16) {
                    notificationCard
                    voiceCard

                    DarkCard(title: "Display") {
                        Toggle(isOn: $biggerText) {
                            SettingsRow(icon: "textformat.size", color: .blue, title: "Bigger text",
                                        subtitle: "Makes all the words in HEARTS larger") { EmptyView() }
                        }
                        .toggleStyle(HeartsToggleStyle())
                    }

                    DarkCard(title: "Care team") {
                        Button {
                            openURL(client.clinicianWebsite)
                        } label: {
                            SettingsRow(icon: "stethoscope", color: .teal, title: "Clinician website",
                                        subtitle: "Where your doctors see your profile and questions") {
                                Image(systemName: "arrow.up.right")
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(PressableStyle())

                        divider

                        Button {
                            seenTour = false
                            dismiss()
                        } label: {
                            SettingsRow(icon: "sparkles", color: heartsBlue, title: "Show the welcome tour",
                                        subtitle: "See the intro screens again") { EmptyView() }
                        }
                        .buttonStyle(PressableStyle())

                        divider

                        Button {
                            Task {
                                try? await client.resetDemo()
                                resetDone = true
                            }
                        } label: {
                            SettingsRow(icon: "arrow.counterclockwise", color: .gray, title: "Reset demo weeks",
                                        subtitle: resetDone ? "Done! The demo patients' weeks are back." : "Puts the fake patients' pretend weeks back") { EmptyView() }
                        }
                        .buttonStyle(PressableStyle())
                    }

                    // The official HEARTS logo
                    Image("HeartsLogo")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(heartsBlueBright)
                        .frame(maxWidth: 220)
                        .padding(.top, 10)

                    Text("HEARTS gives general tips from heart failure guidelines. It is not a medical device and does not replace your doctor.")
                        .font(.hearts(.subheadline))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 30)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .alert("Notifications are off", isPresented: $permissionDenied) {
            Button("OK") {}
        } message: {
            Text("Turn on notifications for HEARTS in the iPad's Settings app.")
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 1)
    }

    // MARK: Notifications

    private var notificationCard: some View {
        DarkCard(title: "Notifications") {
            Toggle(isOn: $notificationsOn) {
                SettingsRow(icon: "bell.badge.fill", title: "Notifications",
                            subtitle: "HEARTS lets you know when today is risky for your heart") { EmptyView() }
            }
            .toggleStyle(HeartsToggleStyle())
            .onChange(of: notificationsOn) { _, isOn in
                guard isOn else {
                    NotificationManager.shared.updateMorningReminder()
                    return
                }
                Task {
                    let allowed = await NotificationManager.shared.askPermission()
                    if !allowed {
                        notificationsOn = false
                        permissionDenied = true
                    }
                    NotificationManager.shared.updateMorningReminder()
                }
            }

            if notificationsOn {
                divider
                Toggle(isOn: $morningReminder) {
                    SettingsRow(icon: "sunrise.fill", color: .orange, title: "Morning risk check",
                                subtitle: "Today's risk, why, and one thing to do") { EmptyView() }
                }
                .toggleStyle(HeartsToggleStyle())
                .onChange(of: morningReminder) { _, _ in NotificationManager.shared.updateMorningReminder() }

                if morningReminder {
                    HStack {
                        Text("Every day at")
                            .font(.hearts(.title3, .semibold))
                        Spacer()
                        DatePicker("", selection: reminderTime, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .tint(heartsRed)
                    }
                    .padding(.leading, 54)
                }

                divider
                Toggle(isOn: $notifyAir) {
                    SettingsRow(icon: "aqi.high", color: .purple, title: "Bad air days") { EmptyView() }
                }
                .toggleStyle(HeartsToggleStyle())
                Toggle(isOn: $notifyHeat) {
                    SettingsRow(icon: "thermometer.sun.fill", color: .orange, title: "Heat, cold, and weather alerts") { EmptyView() }
                }
                .toggleStyle(HeartsToggleStyle())
                Toggle(isOn: $notifyRisk) {
                    SettingsRow(icon: "heart.fill", title: "High risk days") { EmptyView() }
                }
                .toggleStyle(HeartsToggleStyle())

                Button {
                    NotificationManager.shared.sendTest()
                    testSent = true
                } label: {
                    Label(testSent ? "Sent! Check the top of your screen" : "Send a test notification",
                          systemImage: "paperplane.fill")
                }
                .buttonStyle(HeartsButtonStyle(color: Color(white: 0.22)))
                .padding(.top, 4)
            }
        }
    }

    // DatePicker needs a Date, but we save the hour and minute
    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: reminderHour, minute: reminderMinute, second: 0, of: Date()) ?? Date()
        } set: { newValue in
            reminderHour = Calendar.current.component(.hour, from: newValue)
            reminderMinute = Calendar.current.component(.minute, from: newValue)
            NotificationManager.shared.updateMorningReminder()
        }
    }

    // MARK: Voice

    private var voiceCard: some View {
        DarkCard(title: "Voice") {
            Toggle(isOn: $voiceMode) {
                SettingsRow(icon: "speaker.wave.2.fill", color: .indigo, title: "Voice mode",
                            subtitle: "HEARTS reads its answers out loud") { EmptyView() }
            }
            .toggleStyle(HeartsToggleStyle())

            if voiceMode {
                divider
                // Pick a voice (our own menu button instead of Apple's picker row)
                HStack {
                    Text("Voice")
                        .font(.hearts(.title3, .semibold))
                    Spacer()
                    Menu {
                        Button("Best calm voice") { voiceId = "" }
                        ForEach(voice.womenVoices, id: \.identifier) { option in
                            Button(voiceName(option)) { voiceId = option.identifier }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(currentVoiceName)
                                .font(.hearts(.headline))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(white: 0.2), in: Capsule())
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Speed")
                        .font(.hearts(.title3, .semibold))
                    HStack(spacing: 12) {
                        Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
                        Slider(value: $voiceSpeed, in: 0.6...1.1)
                            .tint(heartsRed)
                        Image(systemName: "hare.fill").foregroundStyle(.secondary)
                    }
                }

                Button {
                    if voice.isSpeaking {
                        voice.stop()
                    } else {
                        voice.speak("Hi, I'm HEARTS. The air looks good today. Take your time, enjoy a short walk, and remember to drink some water.")
                    }
                } label: {
                    Label(voice.isSpeaking ? "Stop" : "Hear a sample",
                          systemImage: voice.isSpeaking ? "stop.circle.fill" : "play.circle.fill")
                }
                .buttonStyle(HeartsButtonStyle(color: .indigo))

                Text("Tip: for a more natural voice, download an \"Enhanced\" voice like Martha or Susan in the iPad's Settings > Accessibility > Read & Speak > Voices > English.")
                    .font(.hearts(.subheadline))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var currentVoiceName: String {
        if voiceId.isEmpty { return "Best calm voice" }
        return voice.womenVoices.first { $0.identifier == voiceId }.map(voiceName) ?? "Best calm voice"
    }

    private func voiceName(_ voice: AVSpeechSynthesisVoice) -> String {
        let quality: String
        switch voice.quality {
        case .premium: quality = " (Premium)"
        case .enhanced: quality = " (Enhanced)"
        default: quality = ""
        }
        let accent = voice.language == "en-GB" ? " · British" : voice.language == "en-AU" ? " · Australian" : voice.language == "en-IE" ? " · Irish" : ""
        return voice.name + quality + accent
    }
}
