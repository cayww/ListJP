import Foundation
import AVFoundation
import os
#if canImport(UIKit)
import UIKit
#endif

private let speechLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "NihonList", category: "Speech")

/// 单次发音：走媒体音量并压低其他音频；只在前台播放，结束后立即释放会话，
/// 因此不会留下 Now Playing / 灵动岛入口。
func configureShortSpeechAudioSession(tts: Bool = false) {
    let session = AVAudioSession.sharedInstance()
    do {
        try session.setCategory(.playback, mode: tts ? .voicePrompt : .default, options: [.duckOthers])
        try session.setActive(true)
    } catch {
        speechLogger.error("AVAudioSession short speech setup failed: \(error.localizedDescription, privacy: .public)")
    }
}

/// 连续后台播放（听写模式 / 真题听力）：由 NowPlayingCenter 统一激活。
func configureContinuousAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
        try session.setCategory(.playback, mode: .spokenAudio, options: [])
        try session.setActive(true)
    } catch {
        speechLogger.error("AVAudioSession continuous playback setup failed: \(error.localizedDescription, privacy: .public)")
    }
}

/// 仅当没有连续后台播放占用会话时才关闭音频会话，让被压低的音乐恢复。
func deactivateAudioSessionIfIdle() {
    guard !NowPlayingCenter.shared.hasActivePlayback else { return }
    let session = AVAudioSession.sharedInstance()
    do {
        try session.setActive(false, options: .notifyOthersOnDeactivation)
    } catch {
        speechLogger.error("AVAudioSession deactivation failed: \(error.localizedDescription, privacy: .public)")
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
        synthesizer.delegate = self
        #if canImport(UIKit)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        #endif
    }

    var isSpeaking: Bool { synthesizer.isSpeaking || (audioPlayer?.isPlaying ?? false) }

    /// 系统是否提供日语 TTS 语音；没有对应语音时视为系统不支持，直接不发音。
    static var japaneseTTSAvailable: Bool {
        AVSpeechSynthesisVoice(language: "ja-JP") != nil
    }

    /// 普通单次发音只在 App 内播放；离开 App 就停掉，避免短音频出现在灵动岛。
    @objc private func handleDidEnterBackground() {
        guard !NowPlayingCenter.shared.hasActivePlayback else { return }
        stop()
    }

    /// 优先播放词库对应的已下载发音，缺失时回退系统日语 TTS。
    /// `background` 仅在连续听词单队列里传 true，沿用 NowPlayingCenter 的后台会话。
    func speak(word: VocabWord, rate: Double = 0.45, background: Bool = false, completion: (() -> Void)? = nil) {
        stop()
        requestGeneration += 1
        let gen = requestGeneration
        let library = VocabStore.shared.library(for: word.id) ?? VocabStore.shared.library
        AudioCache.shared.requestAudio(for: word.id, library: library) { [weak self] url in
            guard let self, gen == self.requestGeneration else { return }
            if let url, let player = try? AVAudioPlayer(contentsOf: url) {
                self.audioPlayer = player
                player.delegate = self
                self.finishHandler = completion
                if background {
                    configureContinuousAudioSession()
                } else {
                    configureShortSpeechAudioSession()
                }
                if player.play() { return }
                self.audioPlayer = nil
                self.finishHandler = nil
                deactivateAudioSessionIfIdle()
            }
            self.speak(word.k, language: "ja-JP", rate: Float(rate), background: background, completion: completion)
        }
    }

    /// 优先播放随 App 附带的假名真人录音（`kana-<clip>.mp3`），缺失时回退系统日语 TTS。
    @discardableResult
    func speakKana(clip: String, text: String, rate: Float = 0.45) -> Bool {
        stop()
        requestGeneration += 1
        if let url = Bundle.module.url(forResource: "kana-\(clip)", withExtension: "mp3"),
           let player = try? AVAudioPlayer(contentsOf: url) {
            audioPlayer = player
            player.delegate = self
            finishHandler = nil
            configureShortSpeechAudioSession()
            if player.play() { return true }
            audioPlayer = nil
            deactivateAudioSessionIfIdle()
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
        requestGeneration += 1
        let gen = requestGeneration
        ExampleAudioCache.shared.requestAudio(for: rawText) { [weak self] url in
            guard let self, gen == self.requestGeneration else { return }
            if let url, let player = try? AVAudioPlayer(contentsOf: url) {
                self.audioPlayer = player
                player.delegate = self
                self.finishHandler = completion
                configureShortSpeechAudioSession()
                if player.play() { return }
                self.audioPlayer = nil
                self.finishHandler = nil
                deactivateAudioSessionIfIdle()
            }
            guard let speech = fallbackSpeech else {
                completion?()
                return
            }
            self.speak(speech, language: "ja-JP", rate: rate, completion: completion)
        }
    }

    func speak(
        _ text: String,
        language: String = "ja-JP",
        rate: Float = 0.45,
        background: Bool = false,
        completion: (() -> Void)? = nil
    ) {
        stop()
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
        if background {
            configureContinuousAudioSession()
        } else {
            configureShortSpeechAudioSession(tts: true)
        }
        synthesizer.speak(utterance)
    }

    func stop() {
        requestGeneration += 1
        finishHandler = nil
        audioPlayer?.delegate = nil
        audioPlayer?.stop()
        audioPlayer = nil
        synthesizer.stopSpeaking(at: .immediate)
        deactivateAudioSessionIfIdle()
    }

    private func finishPlayback() -> (() -> Void)? {
        let handler = finishHandler
        finishHandler = nil
        // 先释放短语音会话，再交给调用方决定是否继续下一段。
        deactivateAudioSessionIfIdle()
        return handler
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finishPlayback()?()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        audioPlayer = nil
        finishPlayback()?()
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