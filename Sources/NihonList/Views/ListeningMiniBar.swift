import SwiftUI

/// 全局迷你控制条：听词单播放时显示当前单词、进度与暂停/关闭按钮。
struct ListeningMiniBar: View {
    @ObservedObject private var service = ListeningQueueService.shared

    var body: some View {
        if service.isActive, let word = service.currentWord {
            HStack(spacing: 8) {
                Image(systemName: "headphones")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.brandAccent)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.brandAccent.opacity(0.12)))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text(word.w)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    if !word.k.isEmpty {
                        Text(word.k)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(service.playlistTitle)，\(word.w) \(word.k)，第 \(service.index + 1) 个，共 \(service.total) 个")

                Spacer(minLength: 4)

                Text("\(service.index + 1)/\(service.total)")
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)

                Button {
                    service.toggle()
                } label: {
                    Image(systemName: service.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.accentFill))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(service.isPlaying ? "暂停听词单" : "继续听词单")

                Button {
                    service.stop()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("结束听词单")
            }
            .padding(.leading, 12)
            .padding(.trailing, 2)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.6)
            )
            .shadow(color: Color.black.opacity(0.10), radius: 12, y: 4)
            .padding(.horizontal, 16)
        }
    }
}