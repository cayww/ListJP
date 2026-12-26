import Foundation
import MediaPlayer
import UIKit

/// 锁屏 / 控制中心可控制的播放源（真题听力、听写模式）。
protocol NowPlayingControllable: AnyObject {
    var isPlaying: Bool { get }
    var supportsSeek: Bool { get }
    var supportsTrackNavigation: Bool { get }
    func play()
    func pause()
    func toggle()
    func seek(to time: TimeInterval)
    func skip(_ delta: TimeInterval)
    func next()
    func previous()
}

/// 统一接管系统 Now Playing 与远程控制，避免多个播放器实例互相抢占控制命令。
final class NowPlayingCenter {
    static let shared = NowPlayingCenter()

    private weak var active: NowPlayingControllable?
    private var configured = false

    var hasActivePlayback: Bool { active != nil }

    func isActive(_ controller: NowPlayingControllable) -> Bool { active === controller }

    private init() {}

    func activate(_ controller: NowPlayingControllable) {
        configureIfNeeded()
        active = controller
        configureContinuousAudioSession()
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = true
        cc.pauseCommand.isEnabled = true
        cc.togglePlayPauseCommand.isEnabled = true
        cc.skipForwardCommand.isEnabled = controller.supportsSeek
        cc.skipBackwardCommand.isEnabled = controller.supportsSeek
        cc.changePlaybackPositionCommand.isEnabled = controller.supportsSeek
        cc.nextTrackCommand.isEnabled = controller.supportsTrackNavigation
        cc.previousTrackCommand.isEnabled = controller.supportsTrackNavigation
    }

    func deactivate(_ controller: NowPlayingControllable) {
        guard active === controller else { return }
        active = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        deactivateAudioSessionIfIdle()
    }

    func update(_ info: [String: Any], from controller: NowPlayingControllable) {
        guard active === controller else { return }
        var payload = info
        payload[MPMediaItemPropertyArtwork] = Self.artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = payload
        if let active {
            MPNowPlayingInfoCenter.default().playbackState = active.isPlaying ? .playing : .paused
        }
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        configured = true
        let cc = MPRemoteCommandCenter.shared()

        cc.skipForwardCommand.preferredIntervals = [15]
        cc.skipBackwardCommand.preferredIntervals = [15]

        cc.playCommand.addTarget { [weak self] _ in
            self?.runOnMain { $0.play() }
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            self?.runOnMain { $0.pause() }
            return .success
        }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.runOnMain { $0.toggle() }
            return .success
        }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let position = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.runOnMain { $0.seek(to: position.positionTime) }
            return .success
        }
        cc.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            self?.runOnMain { $0.skip(interval > 0 ? interval : 15) }
            return .success
        }
        cc.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            self?.runOnMain { $0.skip(-abs(interval)) }
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            self?.runOnMain { $0.next() }
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            self?.runOnMain { $0.previous() }
            return .success
        }
    }

    private func runOnMain(_ body: @escaping (NowPlayingControllable) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let controller = self?.active else { return }
            body(controller)
        }
    }

    /// 朱印风格的默认锁屏封面。
    static let artwork: MPMediaItemArtwork = {
        let size = CGSize(width: 512, height: 512)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            let bounds = CGRect(origin: .zero, size: size)
            UIColor(red: 0.965, green: 0.945, blue: 0.905, alpha: 1).setFill()
            ctx.fill(bounds)

            UIColor(red: 0.698, green: 0.227, blue: 0.153, alpha: 1).setFill()
            let seal = UIBezierPath(roundedRect: CGRect(x: 86, y: 86, width: 340, height: 340), cornerRadius: 58)
            seal.fill()

            UIColor.white.withAlphaComponent(0.55).setStroke()
            let inner = UIBezierPath(roundedRect: CGRect(x: 112, y: 112, width: 288, height: 288), cornerRadius: 40)
            inner.lineWidth = 5
            inner.stroke()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "HiraMinProN-W6", size: 215) ?? UIFont.systemFont(ofSize: 215, weight: .bold),
                .foregroundColor: UIColor.white,
            ]
            let text = "済" as NSString
            let textSize = text.size(withAttributes: attrs)
            text.draw(
                at: CGPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2 + 4),
                withAttributes: attrs
            )
        }
        return MPMediaItemArtwork(boundsSize: size) { _ in image }
    }()
}