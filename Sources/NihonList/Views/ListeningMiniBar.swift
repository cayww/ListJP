import SwiftUI

/// 全局迷你控制条：听词单在后台播放时显示当前单词、进度与暂停/关闭按钮。
struct ListeningMiniBar: View {
    @ObservedObject private var service = ListeningQueueService.shared

    var body: some View {
        if service.isActive, let word = service.currentWord {
            HStack(spacing: 10) {
                Image(systemName: "headphones")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.brandAccent)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.brandAccent.opacity(0.12)))

                VStack(alignment: .leading, spacing: 2) {
                    Text("锁屏听词单 · \(service.playlistTitle)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Text("\(word.w)  \(word.k)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Text("\(service.index + 1)/\(service.total)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                Button {
                    service.toggle()
                } label: {
                    Image(systemName: service.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.accentFill))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(service.isPlaying ? "暂停听词单" : "继续听词单")
                Button {
                    service.stop()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("结束听词单")
            }
            .padding(.horizontal, 12)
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