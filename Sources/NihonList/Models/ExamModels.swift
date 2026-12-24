import Foundation
import Combine

// MARK: - 内置索引

/// exams_index.json 中的一条试卷元数据（键形如 `N1/normal/<examId>`；另有 4 条 `error` 占位记录）。
struct ExamIndexEntry: Decodable, Identifiable, Hashable {
    var title: String
    var tag: String?
    var type: String?
    var examID: String?
    var isFree: Bool?
    var mediaId: String?
    var bytes: Int?
    var error: String?
    /// 字典键，例如 `N1/normal/j0McriBUDw`；解码后回填。
    var key: String = ""

    var id: String { key }
    var isValid: Bool { error == nil && !(examID ?? "").isEmpty && !(tag ?? "").isEmpty }

    enum CodingKeys: String, CodingKey {
        case title, tag, type, isFree, mediaId, bytes, error
        case examID = "id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        tag = try? c.decode(String.self, forKey: .tag)
        type = try? c.decode(String.self, forKey: .type)
        examID = try? c.decode(String.self, forKey: .examID)
        isFree = try? c.decode(Bool.self, forKey: .isFree)
        mediaId = try? c.decode(String.self, forKey: .mediaId)
        bytes = try? c.decode(Int.self, forKey: .bytes)
        error = try? c.decode(String.self, forKey: .error)
        key = ""
    }

    /// 从「2026年7月」这类标题解析排序用的年月。
    var sortOrder: (year: Int, month: Int) {
        let parts = title.components(separatedBy: "年")
        let year = Int(parts.first?.filter { $0.isNumber } ?? "") ?? 0
        var month = 0
        if parts.count > 1 {
            let rest = parts[1].components(separatedBy: "月").first ?? ""
            month = Int(rest.filter { $0.isNumber }) ?? 0
        }
        return (year, month)
    }
}

/// audio_index.json 中的一条音频记录，`url` 为 Gitee 发行版附件的公开直链。
struct ExamAudioEntry: Codable, Hashable {
    var title: String?
    var tag: String?
    var id: String?
    var repo: String?
    var path: String?
    var bytes: Int?
    var url: String
}

/// 试卷与音频索引：来自内置的 `exams_index.json` / `audio_index.json`。
final class ExamStore {
    static let shared = ExamStore()

    /// 级别顺序：由易到难。
    static let levels = ["N5", "N4", "N3", "N2", "N1"]

    let allExams: [ExamIndexEntry]
    let audioIndex: [String: ExamAudioEntry]

    private init() {
        var loaded: [ExamIndexEntry] = []
        if let url = Bundle.module.url(forResource: "exams_index", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let dict = try? JSONDecoder().decode([String: ExamIndexEntry].self, from: data) {
            loaded = dict.map { key, value in
                var entry = value
                entry.key = key
                return entry
            }
        }
        let valid = loaded.filter { $0.isValid }
        self.allExams = valid.sorted { a, b in
            let ra = Self.levelRank(a.tag), rb = Self.levelRank(b.tag)
            if ra != rb { return ra < rb }
            let ao = a.sortOrder, bo = b.sortOrder
            if ao.year != bo.year { return ao.year > bo.year }
            if ao.month != bo.month { return ao.month > bo.month }
            return a.title > b.title
        }

        var audio: [String: ExamAudioEntry] = [:]
        if let url = Bundle.module.url(forResource: "audio_index", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: ExamAudioEntry].self, from: data) {
            audio = decoded
        }
        self.audioIndex = audio
    }

    private static func levelRank(_ tag: String?) -> Int {
        levels.firstIndex(of: tag ?? "") ?? levels.count
    }

    func exams(level: String) -> [ExamIndexEntry] {
        allExams.filter { $0.tag == level }
    }

    func audio(for exam: ExamIndexEntry) -> ExamAudioEntry? {
        audioIndex[exam.key]
    }
}

// MARK: - 试卷模型

struct ExamDuration: Codable, Hashable {
    var languageKnowledgeReading: Int?
    var listening: Int?
}

struct ExamMeta: Codable, Hashable {
    var title: String?
    var tag: String?
    var listeningNum: Int?
    var readingNum: Int?
    var grammarNum: Int?
    var vocabularyNum: Int?
    var duration: ExamDuration?
    var objectId: String?
    var type: String?
}

/// 兼容选项里混入数字的情况（个别试卷的选项为 `1, 2, 3` 整数）。
private enum ExamRawOption: Decodable {
    case text(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .text("")
            return
        }
        if let s = try? container.decode(String.self) {
            self = .text(s)
            return
        }
        if let i = try? container.decode(Int.self) {
            self = .text(String(i))
            return
        }
        if let d = try? container.decode(Double.self) {
            self = .text(String(d))
            return
        }
        self = .text("")
    }
}

/// 试卷 `671` 区里的一个块：`dataType` 20 = 大题说明，21 = 材料/听力段落，22 = 小题。
struct ExamBlock: Decodable, Hashable {
    var objectId: String
    var dataType: Int?
    var questionType: Int?
    var index: Int?
    var title: String?
    var subtitle: String?
    var translation: String?
    var analysis: String?
    var options: [String]?
    var rightAnswer: String?
    var items: [String]?
    var mediaId: String?
    var identity: [String]?

    private enum CodingKeys: String, CodingKey {
        case objectId, dataType, questionType, index, title, subtitle, translation, analysis, options, rightAnswer, items, mediaId, identity
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        objectId = (try? c.decode(String.self, forKey: .objectId)) ?? ""
        dataType = try? c.decode(Int.self, forKey: .dataType)
        questionType = try? c.decode(Int.self, forKey: .questionType)
        index = try? c.decode(Int.self, forKey: .index)
        title = try? c.decode(String.self, forKey: .title)
        subtitle = try? c.decode(String.self, forKey: .subtitle)
        translation = try? c.decode(String.self, forKey: .translation)
        analysis = try? c.decode(String.self, forKey: .analysis)
        rightAnswer = try? c.decode(String.self, forKey: .rightAnswer)
        items = try? c.decode([String].self, forKey: .items)
        mediaId = try? c.decode(String.self, forKey: .mediaId)
        identity = try? c.decode([String].self, forKey: .identity)
        if let raw = try? c.decode([ExamRawOption].self, forKey: .options) {
            options = raw.map { option -> String in
                switch option {
                case .text(let value): return value
                }
            }
        } else {
            options = nil
        }
    }
}

/// 单个 block 预计算好的纯文本，滚动时直接读取，避免每次重算都跑正则。
struct ExamBlockText {
    let plainTitle: String
    let lineTitle: String
    let plainSubtitle: String
    let plainTranslation: String
    let plainAnalysis: String
    let optionLines: [String]
    let firstStartTime: TimeInterval?
    let lastEndTime: TimeInterval?
}

/// 单份试卷：顶层为 `670`（试卷元信息数组）、`671`（题目块数组）与 `analysis`（富文本解析，未使用）。
struct ExamPaper: Decodable {
    var meta: ExamMeta?
    var blocks: [ExamBlock]
    /// 解码时一次性算好的大纲、题数与每个 block 的纯文本，供视图直接读取。
    let outline: [ExamOutlineSection]
    let totalQuestions: Int
    let texts: [String: ExamBlockText]

    private enum CodingKeys: String, CodingKey {
        case s670 = "670"
        case s671 = "671"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.meta = ((try? container.decode([ExamMeta].self, forKey: .s670)) ?? []).first
        self.blocks = (try? container.decode([ExamBlock].self, forKey: .s671)) ?? []

        var texts: [String: ExamBlockText] = [:]
        texts.reserveCapacity(blocks.count)
        for b in blocks {
            let title = b.title ?? ""
            let subtitle = b.subtitle ?? ""
            texts[b.objectId] = ExamBlockText(
                plainTitle: examPlainText(title),
                lineTitle: examSingleLine(title),
                plainSubtitle: examPlainText(subtitle),
                plainTranslation: examPlainText(b.translation ?? ""),
                plainAnalysis: examPlainText(b.analysis ?? ""),
                optionLines: (b.options ?? []).map { examSingleLine($0) },
                firstStartTime: examFirstStartTime(in: subtitle),
                lastEndTime: examLastEndTime(in: subtitle)
            )
        }
        self.texts = texts
        let built = Self.buildOutline(from: blocks)
        self.outline = built.0
        self.totalQuestions = built.1
    }

    private static func buildOutline(from blocks: [ExamBlock]) -> ([ExamOutlineSection], Int) {
        var byID: [String: ExamBlock] = [:]
        for block in blocks where !block.objectId.isEmpty {
            byID[block.objectId] = block
        }
        let headers = blocks.filter { $0.dataType == 20 }
        var result: [ExamOutlineSection] = []
        var number = 0
        for category in ExamCategory.allCases {
            let catHeaders = headers
                .filter { ExamCategory.from(questionType: $0.questionType) == category }
                .sorted { ($0.index ?? 0) < ($1.index ?? 0) }
            for header in catHeaders {
                var items: [ExamOutlineItem] = []
                for childID in header.items ?? [] {
                    guard let child = byID[childID] else { continue }
                    if child.dataType == 22 {
                        number += 1
                        items.append(.question(ExamQuestion(id: child.objectId, number: number, block: child, category: category)))
                    } else if child.dataType == 21 {
                        items.append(.material(ExamMaterial(id: child.objectId, block: child, category: category)))
                        for qid in child.items ?? [] {
                            guard let q = byID[qid], q.dataType == 22 else { continue }
                            number += 1
                            items.append(.question(ExamQuestion(id: q.objectId, number: number, block: q, category: category)))
                        }
                    }
                }
                let title = examPlainText(header.title ?? "")
                result.append(ExamOutlineSection(id: header.objectId, title: title, category: category, items: items))
            }
        }
        return (result, number)
    }
}

// MARK: - 试卷大纲（大题 → 材料/题目）

enum ExamCategory: String, CaseIterable, Identifiable {
    case vocabulary
    case grammar
    case reading
    case listening

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vocabulary: return "文字・語彙"
        case .grammar: return "文法"
        case .reading: return "読解"
        case .listening: return "聴解"
        }
    }

    static func from(questionType: Int?) -> ExamCategory {
        switch questionType ?? 0 {
        case 11...16: return .vocabulary
        case 21...23: return .grammar
        case 31...36: return .reading
        case 41...46: return .listening
        default: return .vocabulary
        }
    }
}

struct ExamQuestion: Identifiable {
    let id: String
    let number: Int
    let block: ExamBlock
    let category: ExamCategory
}

struct ExamMaterial: Identifiable {
    let id: String
    let block: ExamBlock
    let category: ExamCategory

    /// 听力材料第一句的起始时间（来自 `data-starttime`），用于「播放本段」。
    var startTime: TimeInterval? {
        examFirstStartTime(in: block.subtitle ?? "")
    }
}

enum ExamOutlineItem: Identifiable {
    case material(ExamMaterial)
    case question(ExamQuestion)

    var id: String {
        switch self {
        case .material(let material): return "m-\(material.id)"
        case .question(let question): return "q-\(question.id)"
        }
    }
}

struct ExamOutlineSection: Identifiable {
    let id: String
    let title: String
    let category: ExamCategory
    let items: [ExamOutlineItem]
}

// MARK: - 文本工具

/// 把试卷里的简单 HTML 转成可读纯文本：保留段落换行、去掉标签与常见实体。
func examPlainText(_ raw: String) -> String {
    guard !raw.isEmpty else { return "" }
    var s = raw
    s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
    s = s.replacingOccurrences(of: "</p\\s*>", with: "\n", options: .regularExpression)
    s = s.replacingOccurrences(of: "</div\\s*>", with: "\n", options: .regularExpression)
    s = s.replacingOccurrences(of: "</li\\s*>", with: "\n", options: .regularExpression)
    s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    let entities: [(String, String)] = [
        ("&nbsp;", " "), ("&emsp;", " "), ("&ensp;", " "), ("&#160;", " "),
        ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
        ("&#39;", "'"), ("&apos;", "'"), ("&mdash;", "—"), ("&hellip;", "…"),
    ]
    for (key, value) in entities {
        s = s.replacingOccurrences(of: key, with: value)
    }
    s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    let lines = s.components(separatedBy: "\n").map { line -> String in
        let normalized = line
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{3000}", with: " ")
        var l = normalized.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        l = l.trimmingCharacters(in: .whitespacesAndNewlines)
        return l
    }
    var output: [String] = []
    var lastEmpty = true
    for line in lines {
        if line.isEmpty {
            if !lastEmpty && !output.isEmpty { output.append("") }
            lastEmpty = true
        } else {
            output.append(line)
            lastEmpty = false
        }
    }
    return output.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
}

/// 单行文本（题干、选项）：段落合并为空格。
func examSingleLine(_ raw: String) -> String {
    examPlainText(raw)
        .replacingOccurrences(of: "\n+", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// 从听力材料的 HTML 中取第一句的起始时间（`data-starttime="00:00:06,000"`）。
func examFirstStartTime(in html: String) -> TimeInterval? {
    guard !html.isEmpty else { return nil }
    let pattern = "data-starttime=\"(\\d+):(\\d+):(\\d+)[,\\.](\\d+)\""
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let ns = html as NSString
    guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)) else { return nil }
    func group(_ index: Int) -> Int {
        let range = match.range(at: index)
        guard range.location != NSNotFound else { return 0 }
        return Int(ns.substring(with: range)) ?? 0
    }
    return TimeInterval(group(1) * 3600 + group(2) * 60 + group(3)) + TimeInterval(group(4)) / 1000.0
}

/// 取一段听力材料字幕里最后一句的结束时间（相对该段起点，作为该段时长）。
func examLastEndTime(in html: String) -> TimeInterval? {
    guard !html.isEmpty else { return nil }
    let pattern = "data-endtime=\"(\\d+):(\\d+):(\\d+)[,\\.](\\d+)\""
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let ns = html as NSString
    var last: TimeInterval? = nil
    for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
        func group(_ index: Int) -> Int {
            let range = match.range(at: index)
            guard range.location != NSNotFound else { return 0 }
            return Int(ns.substring(with: range)) ?? 0
        }
        let t = TimeInterval(group(1) * 3600 + group(2) * 60 + group(3)) + TimeInterval(group(4)) / 1000.0
        if last == nil || t > last! { last = t }
    }
    return last
}

extension ExamPaper {
    /// 估算每段听力材料在整场音频中的绝对起点。
    /// 源数据的时间戳是每段各自从 0 开始的字幕时间轴，不能直接用于整场音频定位；
    /// 这里按材料顺序累加各段时长，并把音频总时长与字幕总时长之差（段间停顿、大题说明）平均摊到各段之间。
    func listeningStartTimes(audioDuration: TimeInterval) -> [String: TimeInterval] {
        var materials: [ExamMaterial] = []
        for section in outline where section.category == .listening {
            for item in section.items {
                if case .material(let m) = item { materials.append(m) }
            }
        }
        guard !materials.isEmpty else { return [:] }
        let durations = materials.map { texts[$0.id]?.lastEndTime ?? 0 }
        let captionTotal = durations.reduce(0, +)
        let pause = captionTotal > 0 ? max(0, audioDuration - captionTotal) / TimeInterval(materials.count) : 0
        var result: [String: TimeInterval] = [:]
        var cursor: TimeInterval = 0
        for (i, m) in materials.enumerated() {
            result[m.id] = cursor
            cursor += durations[i] + pause
        }
        return result
    }
}

// MARK: - 答题记录（仅保存在本机）

/// 每套试卷的作答记录：`examId → questionId → 选项下标`，写入 Application Support/NihonList/exam-answers.json。
final class ExamProgressStore: ObservableObject {
    static let shared = ExamProgressStore()

    @Published private(set) var answers: [String: [String: Int]] = [:]
    private let fileURL: URL

    private init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = support.appendingPathComponent("NihonList", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("exam-answers.json")
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: [String: Int]].self, from: data) {
            answers = decoded
        }
    }

    func answer(examID: String, questionID: String) -> Int? {
        answers[examID]?[questionID]
    }

    func answeredCount(examID: String) -> Int {
        answers[examID]?.count ?? 0
    }

    var totalAnswered: Int {
        answers.values.reduce(0) { $0 + $1.count }
    }

    /// 每题只记录首次选择，已答过的题不再改动。
    func setAnswer(examID: String, questionID: String, option: Int) {
        guard answers[examID]?[questionID] == nil else { return }
        answers[examID, default: [:]][questionID] = option
        save()
    }

    func reset(examID: String) {
        guard answers[examID] != nil else { return }
        answers[examID] = nil
        save()
    }

    func resetAll() {
        answers = [:]
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(answers) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
