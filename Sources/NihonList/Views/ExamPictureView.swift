import SwiftUI

/// 真题配图：从 R2 按需加载并缓存，点击可全屏放大查看。
struct ExamPictureView: View {
    let imageId: String

    @State private var image: UIImage?
    @State private var loading = true
    @State private var failed = false
    @State private var retry = 0
    @State private var showFullscreen = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { showFullscreen = true }
            } else if loading {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("配图加载中")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
            } else {
                Button {
                    retry += 1
                } label: {
                    Label("配图加载失败，点按重试", systemImage: "arrow.clockwise")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
                }
                .buttonStyle(.plain)
            }
        }
        .task(id: "\(imageId):\(retry)") {
            loading = true
            failed = false
            let loaded = await ExamPictureStore.shared.image(for: imageId)
            image = loaded
            loading = false
            failed = loaded == nil
        }
        .fullScreenCover(isPresented: $showFullscreen) {
            ExamPictureFullscreenView(image: image)
        }
    }
}

private struct ExamPictureFullscreenView: View {
    let image: UIImage?
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image {
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: UIScreen.main.bounds.width * scale,
                               height: UIScreen.main.bounds.height * scale)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .gesture(
                    MagnificationGesture()
                        .onChanged { scale = max(1, min(4, $0)) }
                )
                .onTapGesture(count: 2) { scale = scale > 1 ? 1 : 2 }
            }
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(16)
            }
        }
    }
}
