import Foundation
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif

/// Route TTS through the media volume and ignore the hardware ringer/silent switch.
/// By default AVSpeechSynthesizer follows the ringer volume and is silenced by the mute switch.
func configureSpeechAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
        try session.setCategory(.playback, mode: .default, options: [])
        try session.setActive(true)
    } catch {
        print("AVAudioSession setup failed: \(error)")
    }
}

/// Thin wrapper around AVSpeechSynthesizer + downloaded pronunciation audio.
/// Plays the library-matched recording (NHK for standard, TTS for extended) when available, falling back to system TTS.
final class SpeechService: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    static let shared = SpeechService()

    private let synthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var finishHandler: (() -> Void)?
    private var requestGeneration = 0

    override private init() {
        super.init()
        configureSpeechAudioSession()
        synthesizer.delegate = self
    }

    var isSpeaking: Bool { synthesizer.isSpeaking || (audioPlayer?.isPlaying ?? false) }

    /// 系统是否提供日语 TTS 语音；没有对应语音时视为系统不支持，直接不发音。
    static var japaneseTTSAvailable: Bool {
        AVSpeechSynthesisVoice(language: "ja-JP") != nil
    }

    /// 优先播放词库对应的已下载发音，缺失时回退系统日语 TTS。
    func speak(word: VocabWord, rate: Double = 0.45, completion: (() -> Void)? = nil) {
        stop()
        configureSpeechAudioSession()
        requestGeneration += 1
        let gen = requestGeneration
        let library = VocabStore.shared.library(for: word.id) ?? VocabStore.shared.library
        AudioCache.shared.requestAudio(for: word.id, library: library) { [weak self] url in
            guard let self, gen == self.requestGeneration else { return }
            if let url, let player = try? AVAudioPlayer(contentsOf: url) {
                self.audioPlayer = player
                player.delegate = self
                self.finishHandler = completion
                if player.play() { return }
                self.audioPlayer = nil
            }
            self.speak(word.k, language: "ja-JP", rate: Float(rate), completion: completion)
        }
    }

    /// 优先播放随 App 附带的假名真人录音（`kana-<clip>.mp3`），缺失时回退系统日语 TTS。
    @discardableResult
    func speakKana(clip: String, text: String, rate: Float = 0.45) -> Bool {
        stop()
        configureSpeechAudioSession()
        requestGeneration += 1
        if let url = Bundle.module.url(forResource: "kana-\(clip)", withExtension: "mp3"),
           let player = try? AVAudioPlayer(contentsOf: url) {
            audioPlayer = player
            player.delegate = self
            finishHandler = nil
            if player.play() { return true }
            audioPlayer = nil
        }
        speak(text, language: "ja-JP", rate: rate)
        return false
    }

    /// 优先播放例句 / 句型的真实音频（按原始文本查表），未命中回退系统 TTS（使用清洗后的朗读文本）。
    func speakExample(
        rawText: String,
        fallbackSpeech: String?,
        rate: Float = 0.45,
        completion: (() -> Void)? = nil
    ) {
        stop()
        configureSpeechAudioSession()
        requestGeneration += 1
        let gen = requestGeneration
        ExampleAudioCache.shared.requestAudio(for: rawText) { [weak self] url in
            guard let self, gen == self.requestGeneration else { return }
            if let url, let player = try? AVAudioPlayer(contentsOf: url) {
                self.audioPlayer = player
                player.delegate = self
                self.finishHandler = completion
                if player.play() { return }
                self.audioPlayer = nil
            }
            guard let speech = fallbackSpeech else {
                completion?()
                return
            }
            self.speak(speech, language: "ja-JP", rate: rate, completion: completion)
        }
    }

    func speak(_ text: String, language: String = "ja-JP", rate: Float = 0.45, completion: (() -> Void)? = nil) {
        stop()
        configureSpeechAudioSession()
        finishHandler = completion
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 系统没有对应语言的 TTS 语音时不发音，避免回退成其他语言的声音。
        guard !trimmed.isEmpty, let voice = AVSpeechSynthesisVoice(language: language) else {
            finishHandler = nil
            completion?()
            return
        }
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = voice
        utterance.rate = max(0.1, min(0.8, rate))
        utterance.pitchMultiplier = 1.0
        synthesizer.speak(utterance)
    }

    func stop() {
        requestGeneration += 1
        finishHandler = nil
        audioPlayer?.stop()
        audioPlayer = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let handler = finishHandler
        finishHandler = nil
        handler?()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let handler = finishHandler
        finishHandler = nil
        handler?()
    }
}

/// Convenience: pronounce a word with the user's rate; uses real audio when bundled.
func pronounce(_ word: VocabWord, rate: Double) {
    ToolHaptic.tap()
    SpeechService.shared.speak(word: word, rate: rate)
}

enum ToolHaptic {
    static func tap() {
        #if canImport(UIKit)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }

    static func success() {
        #if canImport(UIKit)
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
        #endif
    }

    static func warning() {
        #if canImport(UIKit)
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.warning)
        #endif
    }
}
