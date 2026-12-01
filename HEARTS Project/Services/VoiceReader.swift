import AVFoundation
import Observation

// Voice mode: reads HEARTS answers out loud.
// Main voice: Google Gemini text-to-speech through our agent (POST /speak). It sounds like a real,
// calm older woman. If there's no internet or Gemini fails, we fall back to Apple's built-in voice.
// Turn it on in Settings.
@Observable
@MainActor
final class VoiceReader: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    static let shared = VoiceReader()

    var isSpeaking = false
    var isLoading = false          // waiting for Gemini to make the audio
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var speakTask: Task<Void, Never>?

    // "" = Gemini voice (default). Anything else = an Apple voice picked in Settings.
    var usesGemini: Bool {
        (UserDefaults.standard.string(forKey: "voiceId") ?? "").isEmpty
    }

    // Calm, older-sounding voices first. Martha and Susan sound the most like a calm older woman.
    private let favoriteNames = ["Martha", "Susan", "Serena", "Kate", "Moira", "Karen", "Fiona", "Ava", "Allison", "Samantha"]

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    // Every English woman's voice on this device (no robot or joke voices)
    var womenVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && $0.gender == .female }
            .filter { !$0.identifier.contains("eloquence") && !$0.identifier.contains("speech.synthesis.voice") }
            .sorted { score($0) > score($1) }
    }

    // Better sounding (premium / enhanced) voices win, then our favorite names
    private func score(_ voice: AVSpeechSynthesisVoice) -> Int {
        let quality: Int
        switch voice.quality {
        case .premium: quality = 3
        case .enhanced: quality = 2
        default: quality = 1
        }
        let rank = favoriteNames.firstIndex(where: { voice.name.hasPrefix($0) }) ?? 15
        return quality * 20 - rank
    }

    // The voice picked in Settings, or the best one we can find
    var chosenVoice: AVSpeechSynthesisVoice? {
        if let id = UserDefaults.standard.string(forKey: "voiceId"), !id.isEmpty, id != "gemini",
           let voice = AVSpeechSynthesisVoice(identifier: id) {
            return voice
        }
        return womenVoices.first ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    func speak(_ text: String) {
        stop()

        // Play even if the silent switch is on, and turn other audio down while talking
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        if usesGemini {
            isLoading = true
            isSpeaking = true
            speakTask = Task {
                do {
                    let audio = try await geminiAudio(for: cleanUp(text))
                    if Task.isCancelled { return }
                    let newPlayer = try AVAudioPlayer(data: audio)
                    newPlayer.delegate = self
                    newPlayer.enableRate = true
                    let speed = UserDefaults.standard.object(forKey: "voiceSpeed") as? Double ?? 0.85
                    newPlayer.rate = Float(min(max(speed + 0.15, 0.7), 1.2))   // 0.85 in Settings = normal speed
                    player = newPlayer
                    isLoading = false
                    newPlayer.play()
                } catch {
                    if Task.isCancelled { return }
                    // No internet or Gemini is busy: use the Apple voice instead
                    isLoading = false
                    speakWithApple(text)
                }
            }
        } else {
            speakWithApple(text)
        }
    }

    // Asks our agent to turn the text into audio (a WAV file)
    private func geminiAudio(for text: String) async throws -> Data {
        let url = heartsAgentURL.deletingLastPathComponent().appendingPathComponent("speak")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 45
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": text])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw HeartsAgentError(message: "Voice failed")
        }
        return data
    }

    private func speakWithApple(_ text: String) {
        let utterance = AVSpeechUtterance(string: cleanUp(text))
        utterance.voice = chosenVoice
        let speed = UserDefaults.standard.object(forKey: "voiceSpeed") as? Double ?? 0.85
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        utterance.pitchMultiplier = 0.95   // a little lower = calmer
        utterance.preUtteranceDelay = 0.2
        utterance.postUtteranceDelay = 0.1
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        speakTask?.cancel()
        speakTask = nil
        player?.stop()
        player = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isLoading = false
        isSpeaking = false
    }

    // Gemini sends **bold** and bullet points. We don't want her to read the stars out loud.
    private func cleanUp(_ text: String) -> String {
        var result = text
        for symbol in ["**", "*", "#", "•"] {
            result = result.replacingOccurrences(of: symbol, with: "")
        }
        result = result.replacingOccurrences(of: "AQI", with: "A Q I")
        result = result.replacingOccurrences(of: "°F", with: " degrees")
        return result
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }
}
