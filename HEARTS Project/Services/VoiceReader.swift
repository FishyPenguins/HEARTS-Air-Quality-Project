import AVFoundation
import Observation

// Voice mode: reads HEARTS answers out loud with the iPad's built-in voices (instant, works offline).
// We pick a calm, older-sounding woman's voice and slow it down a little so it's easy to follow.
// (We tried a Google Gemini voice, but it took too long to start talking, so we went back to this.)
// Turn it on in Settings.
@Observable
@MainActor
final class VoiceReader: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = VoiceReader()

    var isSpeaking = false
    private let synthesizer = AVSpeechSynthesizer()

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
        if let id = UserDefaults.standard.string(forKey: "voiceId"), !id.isEmpty,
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

        speakWithApple(text)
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
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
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

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }
}
