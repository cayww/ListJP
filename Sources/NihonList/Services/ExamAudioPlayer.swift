import Foundation
import AVFoundation
import Combine

/// 真题听力播放器：基于 AVAudioPlayer 播放本地缓存文件，支持暂停、拖动、±15 秒与倍速。
final class ExamAudioPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {

    @Published private(set) var examID: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var rate: Float = 1.0

    private var player: AVAudioPlayer?
    private var timer: Timer?

    /// 所有存活的播放器实例（弱引用）。任一实例开始播放时暂停其余实例，
    /// 保证试卷「总语音」与「逐题片段」不会叠加播放。
    private static let instances = NSHashTable<ExamAudioPlayer>.weakObjects()

    override init() {
        super.init()
        Self.instances.add(self)
    }

    /// 载入某个考试的本地音频；同一考试重复调用不重置进度。
    func load(examID: String, url: URL) {
        if self.examID == examID, player != nil { return }
        loadResolved(id: examID, url: url)
    }

    /// 载入某道听力题的独立片段；key 由 examID + 文件名组成，切换题目会重新加载。
    func loadClip(examID: String, file: String, url: URL) {
        let id = "\(examID)::\(file)"
        if self.examID == id, player != nil { return }
        loadResolved(id: id, url: url)
    }

    private func loadResolved(id: String, url: URL) {
        stop()
        configureSpeechAudioSession()
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.enableRate = true
        p.rate = rate
        p.delegate = self
        p.prepareToPlay()
        player = p
        self.examID = id
        duration = p.duration
        currentTime = 0
        isPlaying = false
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard let player else { return }
        // 互斥：暂停其他正在播放的试卷音频（总语音 / 逐题片段 / 不同题型播放器）。
        for other in Self.instances.allObjects where other !== self && other.isPlaying {
            other.pause()
        }
        if player.currentTime >= player.duration - 0.05 {
            player.currentTime = 0
        }
        configureSpeechAudioSession()
        player.rate = rate
        if player.play() {
            isPlaying = true
            startTimer()
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        stopTimer()
        if let player { currentTime = player.currentTime }
    }

    func stop() {
        stopTimer()
        player?.stop()
        player?.delegate = nil
        player = nil
        examID = nil
        isPlaying = false
        currentTime = 0
        duration = 0
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        let clamped = min(max(time, 0), player.duration)
        player.currentTime = clamped
        currentTime = clamped
    }

    func skip(_ delta: TimeInterval) {
        seek(to: currentTime + delta)
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        player?.rate = newRate
    }

    private func startTimer() {
        stopTimer()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, let player = self.player else { return }
            self.currentTime = player.currentTime
            if !player.isPlaying && self.isPlaying {
                self.isPlaying = false
                self.stopTimer()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        stopTimer()
        isPlaying = false
        currentTime = player.duration
    }
}
