import SwiftUI

/// 五十音笔顺卡片的数据项。
struct KanaStrokeItem: Identifiable {
    let id = UUID()
    /// 平假名写法，用于发音与拗音拼接键。
    let hira: String
    /// 当前假名表展示的字形（可能是片假名或两个字符的拗音）。
    let display: String
    let romaji: String
}

/// 从随包 KanjiVG 笔顺数据中解析假名笔画；每条路径即一笔。
enum KanaStrokeLoader {
    private static let rawIndex: [String: [String]] = {
        guard let url = Bundle.module.url(forResource: "kana_strokes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: [String]].self, from: data) else {
            return [:]
        }
        return decoded
    }()

    private static var cache: [String: [Path]] = [:]

    static func strokes(for character: String) -> [Path] {
        if let cached = cache[character] { return cached }
        guard let scalar = character.unicodeScalars.first else { return [] }
        let key = String(format: "%04x", scalar.value)
        guard let dStrings = rawIndex[key] else {
            cache[character] = []
            return []
        }
        let paths = dStrings.compactMap { parsePath($0) }.filter { !$0.isEmpty }
        cache[character] = paths
        return paths
    }

    /// 解析 KanjiVG 假名 SVG 中的绝对/相对路径指令（实际数据以 M / c 为主）。
    private static func parsePath(_ d: String) -> Path? {
        let pattern = "[A-Za-z]|-?(?:\\d+\\.?\\d*|\\.\\d+)(?:[eE][-+]?\\d+)?"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = d as NSString
        var tokens: [String] = []
        regex.enumerateMatches(in: d, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match else { return }
            tokens.append(ns.substring(with: match.range))
        }
        guard !tokens.isEmpty else { return nil }

        var path = Path()
        var index = 0
        var command: Character = "M"
        var current = CGPoint.zero
        var start = CGPoint.zero

        func number() -> CGFloat {
            guard index < tokens.count else { return 0 }
            defer { index += 1 }
            return CGFloat(Double(tokens[index]) ?? 0)
        }
        func point(relative: Bool) -> CGPoint {
            let x = number()
            let y = number()
            return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
        }

        while index < tokens.count {
            let token = tokens[index]
            if token.count == 1, let letter = token.first, letter.isLetter {
                command = letter
                index += 1
                if letter == "Z" || letter == "z" {
                    path.closeSubpath()
                    current = start
                }
                continue
            }
            switch command {
            case "M", "m":
                let relative = command == "m"
                let next = point(relative: relative)
                path.move(to: next)
                current = next
                start = next
                command = relative ? "l" : "L"
            case "L", "l":
                let relative = command == "l"
                let next = point(relative: relative)
                path.addLine(to: next)
                current = next
            case "H", "h":
                let x = number()
                let next = CGPoint(x: command == "h" ? current.x + x : x, y: current.y)
                path.addLine(to: next)
                current = next
            case "V", "v":
                let y = number()
                let next = CGPoint(x: current.x, y: command == "v" ? current.y + y : y)
                path.addLine(to: next)
                current = next
            case "C", "c":
                let relative = command == "c"
                let c1 = point(relative: relative)
                let c2 = point(relative: relative)
                let end = point(relative: relative)
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
            default:
                // 非预期标记：跳过当前 token，避免死循环。
                index += 1
            }
        }
        return path
    }
}

/// 单个假名的笔顺画布：浅色完整字形打底，已完成笔画与当前笔画用朱红墨色叠加。
struct KanaGlyphCanvas: View {
    let strokes: [Path]
    let completed: Int
    let current: Int
    let progress: CGFloat

    private let viewBox: CGFloat = 109

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let scale = side / viewBox
            let dx = (geo.size.width - side) / 2
            let dy = (geo.size.height - side) / 2
            let transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
            let style = StrokeStyle(lineWidth: max(3, 3.2 * scale), lineCap: .round, lineJoin: .round)

            ZStack {
                ForEach(strokes.indices, id: \.self) { i in
                    strokes[i]
                        .applying(transform)
                        .stroke(Color.primary.opacity(0.12), style: style)
                }
                ForEach(strokes.indices, id: \.self) { i in
                    if i < completed {
                        strokes[i]
                            .applying(transform)
                            .stroke(Color.brandAccent, style: style)
                    } else if i == current {
                        strokes[i]
                            .applying(transform)
                            .trim(from: 0, to: max(0, min(1, progress)))
                            .stroke(Color.brandAccent, style: style)
                    }
                }
            }
        }
    }
}

/// 假名笔顺教学卡片：逐笔描边动画、分步查看、重播与发音。
struct KanaStrokeSheet: View {
    let item: KanaStrokeItem
    let onSpeak: () -> Void

    @Environment(\.dismiss) private var dismiss
    private let glyphs: [[Path]]
    @State private var completed = 0
    @State private var current = -1
    @State private var progress: CGFloat = 0
    @State private var playback: Task<Void, Never>?

    init(item: KanaStrokeItem, onSpeak: @escaping () -> Void) {
        self.item = item
        self.onSpeak = onSpeak
        self.glyphs = item.display.map { KanaStrokeLoader.strokes(for: String($0)) }
    }

    private var totalStrokes: Int { glyphs.reduce(0) { $0 + $1.count } }
    private var shownCount: Int { current >= 0 ? current + 1 : completed }
    private var isFinished: Bool { completed >= totalStrokes && current < 0 }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Text(item.display)
                    .font(.system(size: 26, weight: .semibold))
                Text(item.romaji)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)
                Spacer()
                Button {
                    onSpeak()
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 38, height: 38)
                        .background(Color.softFill, in: Circle())
                        .foregroundColor(.brandAccent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("播放发音")

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .background(Color.softFill, in: Circle())
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }

            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.card)
                HStack(spacing: 8) {
                    ForEach(glyphs.indices, id: \.self) { g in
                        let offset = glyphs[..<g].reduce(0) { $0 + $1.count }
                        let count = glyphs[g].count
                        KanaGlyphCanvas(
                            strokes: glyphs[g],
                            completed: max(0, min(count, completed - offset)),
                            current: current - offset >= 0 && current - offset < count ? current - offset : -1,
                            progress: progress
                        )
                        .frame(width: glyphSize, height: glyphSize)
                    }
                }
            }
            .frame(height: 246)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { onSpeak() }

            Text(statusText)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
                .monospacedDigit()

            HStack(spacing: 10) {
                Button {
                    step(-1)
                } label: {
                    Label("上一笔", systemImage: "chevron.left")
                        .font(.system(size: 14, weight: .medium))
                }
                .buttonStyle(.bordered)
                .disabled(shownCount <= 0)

                Button {
                    playAll()
                } label: {
                    Label("重播", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentFill)

                Button {
                    step(1)
                } label: {
                    Label("下一笔", systemImage: "chevron.right")
                        .font(.system(size: 14, weight: .medium))
                }
                .buttonStyle(.bordered)
                .disabled(isFinished || totalStrokes == 0)
            }
            .tint(.brandAccent)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppBackground())
        .onAppear {
            onSpeak()
            playAll()
        }
        .onDisappear {
            playback?.cancel()
            playback = nil
            SpeechService.shared.stop()
        }
        .presentationDetents([.height(490)])
        .presentationDragIndicator(.visible)
    }

    private var glyphSize: CGFloat { glyphs.count > 1 ? 132 : 210 }

    private var statusText: String {
        if totalStrokes == 0 { return "暂无笔顺数据" }
        if current >= 0 { return "第 \(current + 1) / \(totalStrokes) 笔" }
        if isFinished { return "共 \(totalStrokes) 笔 · 已显示全部" }
        if completed > 0 { return "已显示 \(completed) / \(totalStrokes) 笔" }
        return "共 \(totalStrokes) 笔"
    }

    private func playAll() {
        playback?.cancel()
        completed = 0
        current = -1
        progress = 0
        guard totalStrokes > 0 else { return }
        let total = totalStrokes
        playback = Task { @MainActor in
            for i in 0..<total {
                if Task.isCancelled { return }
                completed = i
                current = i
                progress = 0
                do {
                    try await Task.sleep(nanoseconds: 120_000_000)
                } catch { return }
                withAnimation(.easeInOut(duration: 0.55)) { progress = 1 }
                do {
                    try await Task.sleep(nanoseconds: 640_000_000)
                } catch { return }
            }
            completed = total
            current = -1
            progress = 0
        }
    }

    private func step(_ delta: Int) {
        playback?.cancel()
        playback = nil
        let target = max(0, min(totalStrokes, shownCount + delta))
        current = -1
        progress = 0
        if delta > 0 && target > 0 {
            completed = target - 1
            current = target - 1
            progress = 0
            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 0.28)) { progress = 1 }
            }
        } else {
            completed = target
        }
    }
}