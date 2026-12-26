import SwiftUI
import PencilKit
import UIKit

/// 手写墨迹持有对象：画布回调直接写入 `data`，编辑器保存与切换模式时读取最新值。
/// `isEmpty` 只在「有/无墨迹」切换时发布，避免笔画过程中频繁触发界面刷新。
final class NoteInkStore: ObservableObject {
    private(set) var data: Data
    @Published private(set) var isEmpty: Bool
    /// 当前挂载的画布；用于保存前同步最新墨迹与清空手写。
    weak var canvas: PKCanvasView?

    init(data: Data = Data()) {
        self.data = data
        self.isEmpty = data.isEmpty
    }

    func update(_ newData: Data, deferPublish: Bool = false) {
        data = newData
        let empty = newData.isEmpty
        guard empty != isEmpty else { return }
        if deferPublish {
            // 拆除画布发生在 SwiftUI 视图更新过程中，把发布变更延后一拍避免与视图更新冲突。
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isEmpty != empty else { return }
                self.isEmpty = empty
            }
        } else {
            isEmpty = empty
        }
    }

    /// 保存前从画布读取一次最新墨迹，避免刚抬笔就点返回时丢最后一笔。
    func syncFromCanvas() {
        guard let canvas else { return }
        let latest = canvas.drawing.dataRepresentation()
        if latest != data { update(latest) }
    }

    /// 清空全部手写笔迹（同步清空正在显示的手写画布）。
    func clear() {
        canvas?.drawing = PKDrawing()
        update(Data())
    }
}

/// 只读手写预览：把手写墨迹渲染成图片，避免在预览模式下挂载可交互画布和工具面板。
struct HandwritingPreviewView: View {
    let data: Data
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var didAttemptRender = false

    var body: some View {
        Group {
            if let image {
                // 显式按图片比例撑开高度，避免可缩放 Image 在纵向 ScrollView 里得不到高度约束。
                Color.clear
                    .aspectRatio(
                        image.size.width / max(image.size.height, 1),
                        contentMode: .fit
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    }
            } else if !data.isEmpty {
                if didAttemptRender {
                    Text("手写内容暂时无法预览")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .center)
                } else {
                    Color.clear.frame(minHeight: 64)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("手写笔记")
        .onAppear { render() }
        .onChange(of: data) { _, _ in render() }
        .onChange(of: displayScale) { _, _ in render() }
    }

    private func render() {
        didAttemptRender = true
        guard !data.isEmpty,
              let drawing = try? PKDrawing(data: data),
              !drawing.strokes.isEmpty else {
            image = nil
            return
        }
        var bounds = drawing.bounds
        guard bounds.width.isFinite, bounds.height.isFinite else {
            image = nil
            return
        }
        // 单笔水平线 / 点可能让 bounds 某个维度为 0；先垫到最小尺寸再向外留白，避免整张图被跳过。
        if bounds.width <= 0 { bounds.size.width = 1 }
        if bounds.height <= 0 { bounds.size.height = 1 }
        bounds = bounds.insetBy(dx: -12, dy: -12)
        image = drawing.image(from: bounds, scale: max(displayScale, 1))
    }
}

/// PencilKit 手写画布：系统工具面板选择笔、橡皮与颜色，墨迹编码为 `PKDrawing.dataRepresentation()`。
struct HandwritingCanvasView: UIViewRepresentable {
    let ink: NoteInkStore

    func makeCoordinator() -> Coordinator {
        Coordinator(ink: ink)
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.delegate = context.coordinator
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        if !ink.data.isEmpty, let drawing = try? PKDrawing(data: ink.data) {
            canvas.drawing = drawing
        }
        context.coordinator.lastSyncedData = ink.data
        context.coordinator.ink.canvas = canvas
        context.coordinator.attachToolPicker(to: canvas)
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        context.coordinator.ink.canvas = uiView
    }

    static func dismantleUIView(_ uiView: PKCanvasView, coordinator: Coordinator) {
        coordinator.flush(from: uiView, deferPublish: true)
        coordinator.toolPicker.setVisible(false, forFirstResponder: uiView)
        coordinator.toolPicker.removeObserver(uiView)
        if coordinator.ink.canvas === uiView {
            coordinator.ink.canvas = nil
        }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let ink: NoteInkStore
        let toolPicker = PKToolPicker()
        var lastSyncedData = Data()
        private var pendingFlush: DispatchWorkItem?

        init(ink: NoteInkStore) {
            self.ink = ink
            super.init()
        }

        func attachToolPicker(to canvas: PKCanvasView) {
            toolPicker.addObserver(canvas)
            DispatchQueue.main.async { [toolPicker, weak canvas] in
                guard let canvas else { return }
                toolPicker.setVisible(true, forFirstResponder: canvas)
                canvas.becomeFirstResponder()
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            pendingFlush?.cancel()
            let work = DispatchWorkItem { [weak self, weak canvasView] in
                guard let self, let canvasView else { return }
                self.flush(from: canvasView)
            }
            pendingFlush = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            flush(from: canvasView)
        }

        func flush(from canvasView: PKCanvasView, deferPublish: Bool = false) {
            pendingFlush?.cancel()
            pendingFlush = nil
            let data = canvasView.drawing.dataRepresentation()
            guard data != lastSyncedData else { return }
            lastSyncedData = data
            ink.update(data, deferPublish: deferPublish)
        }
    }
}
