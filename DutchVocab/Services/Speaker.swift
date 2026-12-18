import AVFoundation

/// Reads Dutch text aloud with the best Dutch voice installed on the device.
@MainActor
final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()

    private lazy var voice: AVSpeechSynthesisVoice? = {
        let dutch = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "nl-NL" }
        return dutch.max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "nl-NL")
    }()

    func speak(_ text: String) {
        // Play even when the ring/silent switch is on.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        synthesizer.speak(utterance)
    }
}
