import Foundation
import Combine
import AVFoundation
import MediaPlayer

/// 「锁屏听词单」：把当前词单的单词与释义做成连续朗读队列，
/// 支持后台播放、锁屏封面、上一首/下一首、暂停与恢复。
final class ListeningQueueService: ObservableObject, NowPlayingControllable {
    static let shared = ListeningQueueService()

    @Published private(set) var isActive = false
    @Published private(set) var isPlaying = false
    @Published private(set) var index = 0
    @Published private(set) var total = 0
    @Published private(set) var currentWord: VocabWord?
    @Published private(set) var playlistTitle = ""

    private var queue: [VocabWord] = []
    private var rate: Double = 0.45
    private var generation = 0

    var supportsSeek: Bool { false }
    var supportsTrackNavigation: Bool { true }

    private init() {}

    func start(words: [VocabWord], title: String, rate: Double) {
        let playable = words.filter { !$0.w.isEmpty || !$0.k.isEmpty }
        guard !playable.isEmpty else { return }
        generation += 1
        SpeechService.shared.stop()
        queue = playable
        playlistTitle = title.isEmpty ? "当前词单" : title
        self.rate = rate
        total = playable.count
        index = 0
        isActive = true
        isPlaying = true
        currentWord = playable[0]
        NowPlayingCenter.shared.activate(self)
        publishNowPlaying()
        playCurrent(generation: generation)
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard isActive, !isPlaying, !queue.isEmpty else { return }
        isPlaying = true
        NowPlayingCenter.shared.activate(self)
        publishNowPlaying()
        beginPlayback()
    }

    func pause() {
        guard isActive else { return }
        generation += 1
        SpeechService.shared.stop()
        isPlaying = false
        publishNowPlaying()
    }

    func next() {
        guard isActive, !queue.isEmpty else { return }
        guard index + 1 < queue.count else {
            stop()
            return
        }
        generation += 1
        SpeechService.shared.stop()
        index += 1
        currentWord = queue[index]
        isPlaying = true
        NowPlayingCenter.shared.activate(self)
        publishNowPlaying()
        playCurrent(generation: generation)
    }

    func previous() {
        guard isActive, !queue.isEmpty else { return }
        generation += 1
        SpeechService.shared.stop()
        index = max(0, index - 1)
        currentWord = queue[index]
        isPlaying = true
        NowPlayingCenter.shared.activate(self)
        publishNowPlaying()
        playCurrent(generation: generation)
    }

    /// 词单队列不支持进度拖动，锁屏只保留上/下一首与播放控制。
    func seek(to time: TimeInterval) {}
    func skip(_ delta: TimeInterval) {}

    func stop() {
        generation += 1
        SpeechService.shared.stop()
        queue = []
        total = 0
        index = 0
        currentWord = nil
        playlistTitle = ""
        isActive = false
        isPlaying = false
        NowPlayingCenter.shared.deactivate(self)
    }

    private func beginPlayback() {
        guard isActive, isPlaying, !queue.isEmpty else { return }
        generation += 1
        playCurrent(generation: generation)
    }

    private func playCurrent(generation gen: Int) {
        guard gen == generation, isActive, isPlaying, index < queue.count else { return }
        let word = queue[index]
        currentWord = word
        publishNowPlaying()

        SpeechService.shared.speak(word: word, rate: rate, background: true) { [weak self] in
            DispatchQueue.main.async {
                guard let self, gen == self.generation, self.isActive, self.isPlaying else { return }
                self.speakMeaning(for: word, generation: gen)
            }
        }
    }

    private func speakMeaning(for word: VocabWord, generation gen: Int) {
        let meaning = word.m.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !meaning.isEmpty, AVSpeechSynthesisVoice(language: "zh-CN") != nil else {
            advance(generation: gen)
            return
        }
        let meaningRate = Float(min(max(rate + 0.05, 0.36), 0.62))
        SpeechService.shared.speak(meaning, language: "zh-CN", rate: meaningRate, background: true) { [weak self] in
            DispatchQueue.main.async {
                guard let self, gen == self.generation, self.isActive, self.isPlaying else { return }
                self.advance(generation: gen)
            }
        }
    }

    private func advance(generation gen: Int) {
        guard gen == generation, isActive, isPlaying else { return }
        guard index + 1 < queue.count else {
            stop()
            return
        }
        index += 1
        currentWord = queue[index]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, gen == self.generation, self.isActive, self.isPlaying else { return }
            self.playCurrent(generation: gen)
        }
    }

    private func publishNowPlaying() {
        guard isActive, !queue.isEmpty, index < queue.count else { return }
        let word = queue[index]
        let display = word.w.isEmpty ? word.k : word.w
        let subtitle = [word.k, word.m]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: display,
            MPMediaItemPropertyArtist: subtitle.isEmpty ? playlistTitle : subtitle,
            MPMediaItemPropertyAlbumTitle: playlistTitle.isEmpty ? "听词单" : "NihonList · \(playlistTitle)",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: index,
            MPNowPlayingInfoPropertyPlaybackQueueCount: total,
        ]
        NowPlayingCenter.shared.update(info)
    }
}