import Foundation

// MARK: - 逐题听力片段索引

/// clip_index.json 中的一条记录：每套试卷对应一个 zip 包，内含 H_<blockId>.mp3（大题说明）与 M_<blockId>.mp3（每题片段）。
struct ExamClipEntry: Decodable, Hashable {
    var url: String
    var bytes: Int
    var examID: String?
    var files: [String] = []
}

/// clip_lines.json 中的逐句时间轴：key 为片段文件名（如 `M_XqXbfJLZ9A.mp3`），值为 `[[start, end], ...]`（秒，相对该片段开头）。
struct ExamClipLinesFile: Decodable {
    /// examID -> (文件名 -> [[start,end]])
    let data: [String: [String: [[Double]]]]
}

/// 逐题片段索引：内置 clip_index.json / clip_lines.json。
final class ExamClipStore {
    static let shared = ExamClipStore()

    let clips: [String: ExamClipEntry]
    private let lines: [String: [String: [(Double, Double)]]]
    private let scriptCacheLock = NSLock()
    private var scriptCache: [String: [(text: String, start: Double, end: Double)]] = [:]

    private init() {
        var c: [String: ExamClipEntry] = [:]
        if let url = Bundle.module.url(forResource: "clip_index", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: ExamClipEntry].self, from: data) {
            c = decoded
        }
        self.clips = c

        var l: [String: [String: [(Double, Double)]]] = [:]
        if let url = Bundle.module.url(forResource: "clip_lines", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let raw = try? JSONDecoder().decode([String: [String: [[Double]]]].self, from: data) {
            for (eid, files) in raw {
                var m: [String: [(Double, Double)]] = [:]
                for (fn, spans) in files {
                    m[fn] = spans.compactMap { pair in
                        guard pair.count >= 2 else { return nil }
                        return (pair[0], pair[1])
                    }
                }
                l[eid] = m
            }
        }
        self.lines = l
    }

    func clip(for exam: ExamIndexEntry) -> ExamClipEntry? {
        clips[exam.key]
    }

    /// 某个片段的逐句时间轴（相对独立片段开头）。
    func lines(examID: String, file: String) -> [(Double, Double)] {
        lines[examID]?[file] ?? []
    }

    /// 给定播放时间，返回当前所在句索引（未命中返回 nil）。
    func lineIndex(examID: String, file: String, at time: TimeInterval) -> Int? {
        let spans = lines(examID: examID, file: file)
        for (i, span) in spans.enumerated() {
            // 允许句间轻微误差，向前兼容到下一句开始前都算当前句
            let start = span.0 - 0.15
            let end = i + 1 < spans.count ? max(span.1, spans[i + 1].0 - 0.05) : span.1 + 0.3
            if time >= start && time <= end { return i }
        }
        return nil
    }

    /// 从试卷字幕 HTML 中按 `<p>` 拆出逐句文本，与 `lines(examID:file:)` 的时间轴一一对应。
    func scriptSentences(subtitle: String, examID: String, file: String) -> [(text: String, start: Double, end: Double)] {
        let cacheKey = "\(examID)::\(file)"
        scriptCacheLock.lock()
        if let cached = scriptCache[cacheKey] {
            scriptCacheLock.unlock()
            return cached
        }
        scriptCacheLock.unlock()

        let spans = lines(examID: examID, file: file)
        let texts = Self.splitParagraphs(subtitle)
        let n = max(texts.count, spans.count)
        var built: [(text: String, start: Double, end: Double)] = []
        built.reserveCapacity(n)
        for i in 0..<n {
            let t = i < texts.count ? texts[i] : ""
            let s = i < spans.count ? spans[i].0 : 0
            let e = i < spans.count ? spans[i].1 : 0
            built.append((text: t, start: s, end: e))
        }
        scriptCacheLock.lock()
        scriptCache[cacheKey] = built
        scriptCacheLock.unlock()
        return built
    }

    private static func splitParagraphs(_ html: String) -> [String] {
        guard !html.isEmpty else { return [] }
        var out: [String] = []
        let pattern = "<p[^>]*>(.*?)</p>"
        let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
        let ns = html as NSString
        if let regex {
            let matches = regex.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length))
            for m in matches {
                if m.numberOfRanges > 1 {
                    let inner = ns.substring(with: m.range(at: 1))
                    let plain = examPlainText(inner)
                    if !plain.isEmpty { out.append(plain) }
                }
            }
        }
        if out.isEmpty {
            let plain = examPlainText(html)
            if !plain.isEmpty { out = plain.components(separatedBy: "\n").filter { !$0.isEmpty } }
        }
        return out
    }
}
