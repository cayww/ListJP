import Foundation
import SwiftUI

/// 逐题听力片段播放器与逐句同步原文。
/// 每道听力题对应一个独立音频片段 `M_<materialId>.mp3`，字幕时间戳相对该片段开头，
/// 因此点题播放、逐句高亮、点句跳转都能精确对应。
struct ExamClipPlayerView: View {
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }
    let exam: ExamIndexEntry
    let materialID: String
    let subtitleHTML: String
    @ObservedObject var clipCache: ExamClipCache
    @ObservedObject var player: ExamAudioPlayer
    let onWillPlay: () -> Void
    /// 是否允许查看逐句原文（考试模式关闭，只保留练习模式）。
    var allowsScript: Bool = true

    @Binding var showScript: Bool
    @State private var activeLine: Int? = nil

    private var examID: String { exam.examID ?? "" }
    private var file: String { "M_\(materialID).mp3" }
    private var clipEntry: ExamClipEntry? { ExamClipStore.shared.clip(for: exam) }
    private var clipID: String { "\(examID)::\(file)" }
    private var isCurrent: Bool { player.examID == clipID }

    var body: some View {
        let sentences = ExamClipStore.shared.scriptSentences(subtitle: subtitleHTML, examID: examID, file: file)
        let local = clipCache.clipURL(examID: examID, file: file)
        let downloading = clipCache.downloading.contains(examID)
        let progress = clipCache.progress[examID] ?? 0
        let failed = clipCache.failed.contains(examID) && !clipCache.hasLocal(examID)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    handlePlay(local: local)
                } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle().fill(Color.accentFill).frame(width: 28, height: 28)
                            if downloading {
                                ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(0.7)
                            } else {
                                Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                        }
                        Text(isCurrent && player.isPlaying ? "暂停本题" : "播放本题")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.primary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(clipEntry == nil || downloading)

                if downloading {
                    Text("下载 \(Int((progress * 100).rounded()))%")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                } else if failed {
                    Text("下载失败，点击重试")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }

                Spacer(minLength: 0)

                if allowsScript && !sentences.isEmpty {
                    Button(showScript ? "收起原文" : "查看原文") {
                        withAnimation(motionAllowed ? MotionSpec.quick : nil) { showScript.toggle() }
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if downloading {
                ProgressView(value: progress)
                    .tint(.brandAccent)
                    .padding(.horizontal, 16)
            }

            if allowsScript && showScript && !sentences.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(sentences.enumerated()), id: \.offset) { idx, item in
                        if !item.text.isEmpty {
                            Button {
                                seekToLine(idx, local: local)
                            } label: {
                                Text(item.text)
                                    .font(.system(size: 15))
                                    .lineSpacing(4)
                                    .foregroundColor(isCurrent && activeLine == idx ? Color.brandAccent : Color.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 2)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .onReceive(player.$currentTime) { t in
                    activeLine = isCurrent ? ExamClipStore.shared.lineIndex(examID: examID, file: file, at: t) : nil
                }
            }
        }
    }

    private func handlePlay(local: URL?) {
        onWillPlay()
        if let local {
            if isCurrent {
                player.toggle()
            } else {
                player.loadClip(examID: examID, file: file, url: local)
                player.play()
            }
            return
        }
        guard let entry = clipEntry, let url = URL(string: entry.url) else { return }
        clipCache.ensureLocal(examID: examID, url: url, expectedBytes: Int64(entry.bytes)) { result in
            guard case .success(let dir) = result,
                  let clip = clipCache.clipURL(examID: examID, file: file) else { return }
            _ = dir
            player.loadClip(examID: examID, file: file, url: clip)
            player.play()
        }
    }

    private func seekToLine(_ idx: Int, local: URL?) {
        guard let local else { return }
        let items = ExamClipStore.shared.scriptSentences(subtitle: subtitleHTML, examID: examID, file: file)
        guard idx < items.count else { return }
        if !isCurrent {
            player.loadClip(examID: examID, file: file, url: local)
        }
        player.seek(to: items[idx].start)
        player.play()
        activeLine = idx
    }
}
