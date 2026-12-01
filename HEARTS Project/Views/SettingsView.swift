import SwiftUI
import AVFoundation

// Settings (the gear in the top right):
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

    @Environment(\.dismiss) private var dismiss
    @State private var permissionDenied = false
    private let client = TwinClient()
    private let voice = VoiceReader.shared

    var body: some View {
        NavigationStack {
            Form {
                notificationSection
                voiceSection

                Section("Display") {
                    Toggle("Bigger text", isOn: $biggerText)
                }

                Section {
                    Link(destination: client.clinicianWebsite) {
                        Label("Open the clinician website", systemImage: "globe")
                    }
                    Button("Reset demo weeks") {
                        Task { try? await client.resetDemo() }
                    }
                } header: {
                    Text("Demo")
                } footer: {
                    Text("HEARTS gives general tips from heart failure guidelines. It is not a medical device and does not replace your doctor.")
                }
            }
            .font(.title3)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        voice.stop()
                        dismiss()
                    }
                    .font(.title3.weight(.semibold))
                }
            }
            .alert("Notifications are off", isPresented: $permissionDenied) {
                Button("OK") {}
            } message: {
                Text("Turn on notifications for HEARTS in the iPad's Settings app.")
            }
        }
    }

    // MARK: Notifications

    private var notificationSection: some View {
        Section {
            Toggle("Notifications", isOn: $notificationsOn)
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
                Toggle("Morning risk check", isOn: $morningReminder)
                    .onChange(of: morningReminder) { _, _ in NotificationManager.shared.updateMorningReminder() }
                if morningReminder {
                    DatePicker("Every day at", selection: reminderTime, displayedComponents: .hourAndMinute)
                }
                Toggle("Bad air days", isOn: $notifyAir)
                Toggle("Heat, cold, and weather alerts", isOn: $notifyHeat)
                Toggle("High risk days", isOn: $notifyRisk)
                Button("Send a test notification") {
                    NotificationManager.shared.sendTest()
                }
            }
        } header: {
            Text("Notifications")
        } footer: {
            Text("Every morning HEARTS tells you today's risk, why, and one thing to do, using the forecast for where you are. Warnings come when the air, heat, or weather turns bad (at most one of each a day).")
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

    private var voiceSection: some View {
        Section {
            Toggle("Voice mode", isOn: $voiceMode)
            if voiceMode {
                Picker("Voice", selection: $voiceId) {
                    Text("HEARTS voice (Google Gemini)").tag("")
                    ForEach(voice.womenVoices, id: \.identifier) { option in
                        Text(voiceName(option)).tag(option.identifier)
                    }
                }
                VStack(alignment: .leading) {
                    Text("Speed")
                    Slider(value: $voiceSpeed, in: 0.6...1.1) {
                        Text("Speed")
                    } minimumValueLabel: {
                        Image(systemName: "tortoise.fill")
                    } maximumValueLabel: {
                        Image(systemName: "hare.fill")
                    }
                }
                Button {
                    if voice.isSpeaking {
                        voice.stop()
                    } else {
                        voice.speak("Hi, I'm HEARTS. The air looks good today. Take your time, enjoy a short walk, and remember to drink some water.")
                    }
                } label: {
                    Label(voice.isLoading ? "Getting voice..." : voice.isSpeaking ? "Stop" : "Hear a sample",
                          systemImage: voice.isSpeaking ? "stop.circle.fill" : "play.circle.fill")
                }
            }
        } header: {
            Text("Voice")
        } footer: {
            Text("HEARTS reads its answers out loud in a calm, natural voice made by Google Gemini (needs internet). If there's no internet it uses the iPad's built-in voice instead. The other voices in the list are the iPad's built-in voices.")
        }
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
