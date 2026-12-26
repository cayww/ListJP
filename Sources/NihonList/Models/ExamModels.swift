import Foundation
import Combine
import os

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

/// audio_index.json 中的一条音频记录，`url` 为 R2 公共域名直链。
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

    /// 各级别考试时长（秒），供试卷信息页与考试倒计时共用。
    static func durationSeconds(tag: String?) -> TimeInterval {
        switch tag {
        case "N1": return 165 * 60
        case "N2": return 155 * 60
        case "N3": return 110 * 60
        case "N4": return 85 * 60
        case "N5": return 85 * 60
        default: return 120 * 60
        }
    }

    /// 各级别分板块参考用时（分钟），与考试总时长一致，仅作信息展示。
    static func sectionMinutes(tag: String?, category: ExamCategory) -> Int {
        switch tag {
        case "N1":
            switch category {
            case .vocabulary: return 30
            case .grammar: return 25
            case .reading: return 50
            case .listening: return 60
            }
        case "N2":
            switch category {
            case .vocabulary: return 30
            case .grammar: return 25
            case .reading: return 45
            case .listening: return 55
            }
        case "N3":
            switch category {
            case .vocabulary: return 20
            case .grammar: return 20
            case .reading: return 40
            case .listening: return 30
            }
        case "N4", "N5":
            switch category {
            case .vocabulary: return 20
            case .grammar: return 15
            case .reading: return 30
            case .listening: return 20
            }
        default:
            switch category {
            case .vocabulary: return 25
            case .grammar: return 20
            case .reading: return 40
            case .listening: return 35
            }
        }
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
    var imageId: String?
    var parentId: String?
    var identity: [String]?

    private enum CodingKeys: String, CodingKey {
        case objectId, dataType, questionType, index, title, subtitle, translation, analysis, options, rightAnswer, items, mediaId, imageId, parentId, identity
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
        imageId = try? c.decode(String.self, forKey: .imageId)
        parentId = try? c.decode(String.self, forKey: .parentId)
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

/// 单个 block 预计算好的富文本 / 纯文本，滚动时直接读取，避免每次重算都跑正则。
struct ExamBlockText {
    let plainTitle: String
    let lineTitle: String
    let plainSubtitle: String
    let plainTranslation: String
    let plainAnalysis: String
    let optionLines: [String]
    /// 保留 `<u>…</u>` 下划线样式的版本（题干、选项、材料）。
    let attributedLineTitle: AttributedString
    let attributedPlainTitle: AttributedString
    let attributedPlainSubtitle: AttributedString
    let attributedOptionLines: [AttributedString]
}

/// 单份试卷：顶层为 `670`（试卷元信息数组）、`671`（题目块数组）与 `analysis`（富文本解析，未使用）。
struct ExamPaper: Decodable {
    var meta: ExamMeta?
    var blocks: [ExamBlock]
    /// 解码时一次性算好的大纲、题数与每个 block 的纯文本，供视图直接读取。
    let outline: [ExamOutlineSection]
    let totalQuestions: Int
    let texts: [String: ExamBlockText]
    /// 按大纲顺序拍平的题目，供导航条与筛选复用。
    let orderedQuestions: [ExamQuestion]
    /// 题目 id → 所属行与材料，供滚动定位 / 切题收起材料时直接查表。
    let locationByQuestionID: [String: ExamQuestionLocation]
    /// 列表行 id（`q-` / `lg-` / `m-`）→ 该行包含的题目 id（按大纲顺序）。
    let questionIDsByRowID: [String: [String]]

    private enum CodingKeys: String, CodingKey {
        case s670 = "670"
        case s671 = "671"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.meta = ((try? container.decode([ExamMeta].self, forKey: .s670)) ?? []).first
        var decodedBlocks = (try? container.decode([ExamBlock].self, forKey: .s671)) ?? []
        Self.enrichListeningOptions(&decodedBlocks)
        self.blocks = decodedBlocks

        var texts: [String: ExamBlockText] = [:]
        texts.reserveCapacity(decodedBlocks.count)
        for b in decodedBlocks {
            let title = b.title ?? ""
            let subtitle = b.subtitle ?? ""
            texts[b.objectId] = ExamBlockText(
                plainTitle: examPlainText(title),
                lineTitle: examSingleLine(title),
                plainSubtitle: examPlainText(subtitle),
                plainTranslation: examPlainText(b.translation ?? ""),
                plainAnalysis: examPlainText(b.analysis ?? ""),
                optionLines: (b.options ?? []).map { examSingleLine($0) },
                attributedLineTitle: examAttributedText(title),
                attributedPlainTitle: examAttributedText(title),
                attributedPlainSubtitle: examAttributedText(subtitle),
                attributedOptionLines: (b.options ?? []).map { examAttributedText($0, singleLine: true) }
            )
        }
        self.texts = texts
        let built = Self.buildOutline(from: decodedBlocks)
        self.outline = built.0
        self.totalQuestions = built.1
        let index = Self.buildQuestionIndex(from: built.0)
        self.orderedQuestions = index.questions
        self.locationByQuestionID = index.locations
        self.questionIDsByRowID = index.rows
    }

    /// 一次扫描建立题目顺序、行定位与材料题号映射，避免滚动/跳题时反复遍历大纲。
    private static func buildQuestionIndex(
        from outline: [ExamOutlineSection]
    ) -> (
        questions: [ExamQuestion],
        locations: [String: ExamQuestionLocation],
        rows: [String: [String]]
    ) {
        var questions: [ExamQuestion] = []
        var locations: [String: ExamQuestionLocation] = [:]
        var rows: [String: [String]] = [:]
        questions.reserveCapacity(outline.reduce(0) { $0 + $1.items.count })
        for section in outline {
            var lastMaterialID: String?
            for item in section.items {
                switch item {
                case .material(let material):
                    lastMaterialID = material.id
                case .question(let question):
                    questions.append(question)
                    let rowID: String
                    if section.category == .listening, let materialID = lastMaterialID {
                        rowID = "lg-\(materialID)"
                    } else {
                        rowID = "q-\(question.id)"
                    }
                    locations[question.id] = ExamQuestionLocation(
                        category: section.category,
                        rowID: rowID,
                        materialID: lastMaterialID
                    )
                    rows[rowID, default: []].append(question.id)
                    if section.category != .listening, let materialID = lastMaterialID {
                        rows["m-\(materialID)", default: []].append(question.id)
                    }
                }
            }
        }
        return (questions, locations, rows)
    }

    // MARK: - 听力选项补全

    /// 部分试卷的听力题只存了 `["1","2","3"]` 这类占位选项：
    /// 一组是文字选项只出现在听力原文里（特に問題3 / 問題4），另一组是原卷配图题。
    /// 解码后统一把能还原的日文选项从所属材料的原文中提取出来，避免界面直接显示「1 1」。
    private static func enrichListeningOptions(_ blocks: inout [ExamBlock]) {
        var indexByID: [String: Int] = [:]
        indexByID.reserveCapacity(blocks.count)
        for (index, block) in blocks.enumerated() where !block.objectId.isEmpty {
            indexByID[block.objectId] = index
        }
        var materialIndexByQuestion: [String: Int] = [:]
        for (index, block) in blocks.enumerated() {
            for childID in block.items ?? [] {
                materialIndexByQuestion[childID] = index
            }
        }

        for index in blocks.indices {
            let block = blocks[index]
            guard block.dataType == 22,
                  ExamCategory.from(questionType: block.questionType) == .listening,
                  let current = block.options,
                  !current.isEmpty,
                  current.allSatisfy(isPlaceholderOption) else { continue }

            let materialIndex = materialIndexByQuestion[block.objectId]
                ?? block.parentId.flatMap { indexByID[$0] }
            if let materialIndex,
               let parsed = numberedOptions(fromHTML: blocks[materialIndex].subtitle ?? "", count: current.count) {
                blocks[index].options = parsed
            } else if !(block.imageId ?? "").isEmpty {
                // 选项内容画在配图里，清空占位文本，由视图显示配图 + 编号按钮。
                blocks[index].options = Array(repeating: "", count: current.count)
            } else {
                blocks[index].options = Array(repeating: "录音选项（原文暂缺）", count: current.count)
            }
        }
    }

    private static func isPlaceholderOption(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let placeholders: Set<String> = [
            "1", "2", "3", "4",
            "１", "２", "３", "４",
            "①", "②", "③", "④",
            "⑴", "⑵", "⑶", "⑷",
            "❶", "❷", "❸", "❹"
        ]
        if placeholders.contains(trimmed) { return true }
        if trimmed.count <= 2, let first = trimmed.first, optionIndex(for: first) != nil {
            return trimmed.dropFirst().allSatisfy { ".．、:：)）".contains($0) }
        }
        return false
    }

    private static func optionIndex(for character: Character) -> Int? {
        switch character {
        case "1", "１", "①", "⑴", "❶": return 1
        case "2", "２", "②", "⑵", "❷": return 2
        case "3", "３", "③", "⑶", "❸": return 3
        case "4", "４", "④", "⑷", "❹": return 4
        default: return nil
        }
    }

    /// 从听力原文末尾的编号行里取出第 1…count 个选项。
    /// 兼容 `1．…`、`1. …`、`1　…`、`1…` 与 `① …` 等写法，从后往前找，避免误取对话里的数字。
    private static func numberedOptions(fromHTML html: String, count: Int) -> [String]? {
        guard count > 0 else { return nil }
        let lines = examPlainText(html)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard lines.count >= count else { return nil }

        var found = Array<String?>(repeating: nil, count: count)
        var upperBound = lines.count - 1
        for number in stride(from: count, through: 1, by: -1) {
            var matched: (index: Int, text: String)?
            if upperBound >= 0 {
                for lineIndex in stride(from: upperBound, through: 0, by: -1) {
                    if let text = optionText(fromLine: lines[lineIndex], number: number) {
                        matched = (lineIndex, text)
                        break
                    }
                }
            }
            guard let matched else { return nil }
            found[number - 1] = matched.text
            upperBound = matched.index - 1
        }
        let result = found.compactMap { $0 }
        return result.count == count ? result : nil
    }

    private static func optionText(fromLine line: String, number: Int) -> String? {
        guard let first = line.first, optionIndex(for: first) == number else { return nil }
        var rest = String(line.dropFirst())
        rest = rest.trimmingCharacters(in: CharacterSet(charactersIn: " \t\u{3000}.．、:：)）"))
        // 去掉第二个符号，如「（1）」或「1．」后再清理空白。
        if let first = rest.first, ".．、:：)）".contains(first) {
            rest = String(rest.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard rest.count >= 1 else { return nil }
        return rest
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
                let rawTitle = header.title ?? ""
                let title = examPlainText(rawTitle)
                result.append(ExamOutlineSection(id: header.objectId, title: title, titleMarkup: rawTitle, category: category, items: items))
            }
        }
        return (result, number)
    }
}

/// 做题模式：由试卷信息页选择后固定进入，不再在试卷内切换。
enum ExamMode: String {
    case practice
    case exam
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

    var subtitle: String {
        switch self {
        case .vocabulary: return "读音、词义与用法"
        case .grammar: return "句型接续与辨析"
        case .reading: return "文章理解与主旨"
        case .listening: return "会话与独白听力"
        }
    }

    var icon: String {
        switch self {
        case .vocabulary: return "book"
        case .grammar: return "list.bullet"
        case .reading: return "doc.text"
        case .listening: return "headphones"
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
    /// 原始大题说明（可能带 `<u>` 下划线与填空空格），供富文本渲染保留标记。
    let titleMarkup: String
    let category: ExamCategory
    let items: [ExamOutlineItem]
}

/// 题目在试卷扁平列表中的位置：所属板块、滚动定位行与最近材料。
struct ExamQuestionLocation {
    let category: ExamCategory
    let rowID: String
    let materialID: String?
}

// MARK: - 文本工具

/// 预编译的试卷文本清洗正则：避免每次调用 examPlainText 都重新编译。
private enum ExamTextRegex {
    static let tagRules: [(NSRegularExpression, String)] = {
        let defs: [(String, String)] = [
            ("<br\\s*/?>", "\n"),
            ("</p\\s*>", "\n"),
            ("</div\\s*>", "\n"),
            ("</li\\s*>", "\n"),
            ("<[^>]+>", ""),
        ]
        return defs.compactMap { pattern, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
            return (regex, replacement)
        }
    }()

    static let spaces: NSRegularExpression? = try? NSRegularExpression(pattern: "[ \\t]+")
    static let newlines: NSRegularExpression? = try? NSRegularExpression(pattern: "\n+")
    static let underlineOpen: NSRegularExpression? = try? NSRegularExpression(pattern: "<u(?:\\s[^>]*)?>", options: [.caseInsensitive])
    static let underlineClose: NSRegularExpression? = try? NSRegularExpression(pattern: "</u\\s*>", options: [.caseInsensitive])
    static let numericEntity: NSRegularExpression? = try? NSRegularExpression(pattern: "&#(?:[xX]([0-9A-Fa-f]+)|([0-9]+));")
    /// `<ruby>` 里给不支持 ruby 的环境看的括号回退，不能留在正文里。
    static let rubyFallback: NSRegularExpression? = try? NSRegularExpression(pattern: "<rp(?:\\s[^>]*)?>.*?</rp>", options: [.caseInsensitive, .dotMatchesLineSeparators])
    static let controlCharacters: NSRegularExpression? = try? NSRegularExpression(pattern: "[\\x{0001}-\\x{0008}\\x{000B}\\x{000C}\\x{000E}-\\x{001F}\\x{007F}-\\x{009F}]")
    static let zeroWidthCharacters: NSRegularExpression? = try? NSRegularExpression(pattern: "[\\x{200B}-\\x{200D}\\x{FEFF}]")

    static func replace(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        let full = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, options: [], range: full, withTemplate: template)
    }

    /// 解码 `&#9315;` / `&#x25CF;` 这类数字 HTML 实体，避免界面直接露出实体源码。
    static func decodeNumericEntities(in text: String) -> String {
        guard let regex = Self.numericEntity else { return text }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        var result = text
        for match in matches.reversed() {
            var value: UInt32?
            if match.range(at: 1).location != NSNotFound {
                value = UInt32(ns.substring(with: match.range(at: 1)), radix: 16)
            } else if match.range(at: 2).location != NSNotFound {
                value = UInt32(ns.substring(with: match.range(at: 2)))
            }
            guard let value, value > 0, let scalar = UnicodeScalar(value),
                  let range = Range(match.range, in: result) else { continue }
            result.replaceSubrange(range, with: String(scalar))
        }
        return result
    }
}

/// 把试卷里的简单 HTML 转成可读纯文本：保留段落换行、去掉标签与常见实体。
func examPlainText(_ raw: String) -> String {
    guard !raw.isEmpty else { return "" }
    var s = raw
    if let rubyFallback = ExamTextRegex.rubyFallback {
        s = ExamTextRegex.replace(rubyFallback, in: s, with: "")
    }
    for (regex, replacement) in ExamTextRegex.tagRules {
        s = ExamTextRegex.replace(regex, in: s, with: replacement)
    }
    let entities: [(String, String)] = [
        ("&nbsp;", " "), ("&emsp;", " "), ("&ensp;", " "), ("&#160;", " "),
        ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
        ("&#39;", "'"), ("&apos;", "'"), ("&mdash;", "—"), ("&hellip;", "…"),
    ]
    for (key, value) in entities {
        s = s.replacingOccurrences(of: key, with: value)
    }
    s = ExamTextRegex.decodeNumericEntities(in: s)
    s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    if let controls = ExamTextRegex.controlCharacters {
        s = ExamTextRegex.replace(controls, in: s, with: " ")
    }
    if let zeroWidth = ExamTextRegex.zeroWidthCharacters {
        s = ExamTextRegex.replace(zeroWidth, in: s, with: "")
    }
    let lines = s.components(separatedBy: "\n").map { line -> String in
        let normalized = line
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{3000}", with: " ")
        var l = normalized
        if let spaces = ExamTextRegex.spaces {
            l = ExamTextRegex.replace(spaces, in: l, with: " ")
        }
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
    var s = examPlainText(raw)
    if let newlines = ExamTextRegex.newlines {
        s = ExamTextRegex.replace(newlines, in: s, with: " ")
    }
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// 把试卷 HTML 转成带下划线的富文本：保留 `<u>…</u>` 的下划线样式（用来标出要选的词 / 填空位置），
/// 其余标签剥离、实体解码与空白规整都复用 `examPlainText` 的规则。
private enum ExamUnderlineMarker {
    static let open = "\u{E001}U\u{E001}"
    static let close = "\u{E001}/U\u{E001}"
    /// 临时保护 `<u>` 内的填空空格，避免 `examPlainText` 把它压缩或裁掉。
    static let space = "\u{E000}"

    /// 只保护下划线内部的 `&nbsp;`，其余空白仍沿用纯文本清洗规则。
    static func protectSpaces(in text: String) -> String {
        var result = ""
        var rest = text[...]
        while let openRange = rest.range(of: open) {
            result += rest[..<openRange.upperBound]
            rest = rest[openRange.upperBound...]
            guard let closeRange = rest.range(of: close) else { break }
            result += rest[..<closeRange.lowerBound]
                .replacingOccurrences(of: "&nbsp;", with: space)
                .replacingOccurrences(of: "&#160;", with: space)
                .replacingOccurrences(of: "\u{00A0}", with: space)
            rest = rest[closeRange.lowerBound...]
        }
        result += rest
        return result
    }
}

private final class ExamAttributedTextBox: NSObject {
    let value: AttributedString
    init(_ value: AttributedString) { self.value = value }
}

private enum ExamAttributedCache {
    /// 错题本列表、笔记页会在每次刷新时重算同一段题干 / 选项富文本，缓存解析结果避免反复跑正则。
    static let shared: NSCache<NSString, ExamAttributedTextBox> = {
        let cache = NSCache<NSString, ExamAttributedTextBox>()
        cache.countLimit = 3000
        return cache
    }()
}

func examAttributedText(_ raw: String, singleLine: Bool = false) -> AttributedString {
    guard !raw.isEmpty else { return AttributedString("") }
    let cacheKey = ((singleLine ? "1:" : "0:") + raw) as NSString
    if let cached = ExamAttributedCache.shared.object(forKey: cacheKey) {
        return cached.value
    }
    var s = raw
    if let open = ExamTextRegex.underlineOpen {
        s = ExamTextRegex.replace(open, in: s, with: ExamUnderlineMarker.open)
    }
    if let close = ExamTextRegex.underlineClose {
        s = ExamTextRegex.replace(close, in: s, with: ExamUnderlineMarker.close)
    }
    var result = AttributedString()
    let protected = ExamUnderlineMarker.protectSpaces(in: s)
    let plain = singleLine ? examSingleLine(protected) : examPlainText(protected)
    var underlined = false
    let scanner = plain
    var index = scanner.startIndex
    while index < scanner.endIndex {
        if scanner[index...].hasPrefix(ExamUnderlineMarker.open) {
            underlined = true
            index = scanner.index(index, offsetBy: ExamUnderlineMarker.open.count)
        } else if scanner[index...].hasPrefix(ExamUnderlineMarker.close) {
            underlined = false
            index = scanner.index(index, offsetBy: ExamUnderlineMarker.close.count)
        } else {
            let next = scanner[index...].range(of: ExamUnderlineMarker.open)
                ?? scanner[index...].range(of: ExamUnderlineMarker.close)
            let end = next?.lowerBound ?? scanner.endIndex
            let chunk = String(scanner[index..<end])
                .replacingOccurrences(of: ExamUnderlineMarker.space, with: " ")
            if !chunk.isEmpty {
                var attr = AttributedString(chunk)
                if underlined { attr.underlineStyle = .single }
                result.append(attr)
            }
            index = end
        }
    }
    ExamAttributedCache.shared.setObject(ExamAttributedTextBox(result), forKey: cacheKey)
    return result
}

// MARK: - 答题记录（仅保存在本机）

/// 每套试卷的作答记录：`examId → questionId → 选项下标`，保存在 SQLite 的 `exam_answers` 表。
private let examProgressLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "NihonList",
    category: "ExamProgress"
)
private let examSessionLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "NihonList",
    category: "ExamSession"
)

@MainActor
final class ExamProgressStore: ObservableObject {
    static let shared = ExamProgressStore()

    @Published private(set) var answers: [String: [String: Int]] = [:]
    private let database: SQLiteDatabase
    private let persistenceQueue = DispatchQueue(label: "com.cay.nihonlist.examprogress", qos: .utility)
    private var initialLoadTask: Task<Void, Never>?

    private init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = support.appendingPathComponent("NihonList", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let database = SQLiteDatabase(url: dir.appendingPathComponent("state.sqlite"))
        self.database = database
        let legacyURL = dir.appendingPathComponent("exam-answers.json")

        let loadTask = Task.detached(priority: .utility) { [weak self] in
            var loaded = database.loadExamAnswers()
            // 旧版本把练习作答存在 JSON 文件里；升级后若数据库为空则迁移一次，避免丢失历史作答。
            if loaded.isEmpty,
               let data = try? Data(contentsOf: legacyURL),
               let legacy = try? JSONDecoder().decode([String: [String: Int]].self, from: data),
               !legacy.isEmpty,
               database.saveExamAnswers(legacy) {
                loaded = legacy
                try? FileManager.default.removeItem(at: legacyURL)
            }
            await MainActor.run { [weak self] in
                self?.answers = loaded
            }
        }
        initialLoadTask = loadTask
    }

    /// 等待启动时的后台读取完成，避免 UI 在作答尚未加载时开始操作。
    func waitForInitialLoad() async {
        await initialLoadTask?.value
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

    /// 写入单题作答；内存立即更新，SQLite 在后台串行队列增量落库。
    func setAnswer(examID: String, questionID: String, option: Int) {
        guard answers[examID]?[questionID] != option else { return }
        answers[examID, default: [:]][questionID] = option
        enqueuePersistence("保存单题作答") { db in
            db.saveExamAnswer(examID: examID, questionID: questionID, option: option)
        }
    }

    func reset(examID: String) {
        guard answers[examID] != nil else { return }
        answers[examID] = nil
        enqueuePersistence("清空试卷作答") { db in
            db.deleteExamAnswers(examID: examID)
        }
    }

    func resetAll() {
        answers = [:]
        enqueuePersistence("清空全部练习作答") { db in
            db.deleteAllExamAnswers()
        }
    }

    /// 用备份或同步结果整体替换练习作答。
    func replaceAll(_ newAnswers: [String: [String: Int]]) {
        guard answers != newAnswers else { return }
        answers = newAnswers
        enqueuePersistence("替换全部练习作答") { db in
            db.saveExamAnswers(newAnswers)
        }
    }

    private func enqueuePersistence(_ action: String, _ work: @escaping (SQLiteDatabase) -> Bool) {
        let database = database
        persistenceQueue.async {
            if !work(database) {
                examProgressLogger.error("\(action, privacy: .public)失败")
            }
        }
    }
}

// MARK: - 考试暂停会话

/// 考试模式暂停后的会话快照：仅用于恢复考试，不影响练习模式的作答记录。
struct ExamSessionSnapshot: Codable, Equatable, Sendable {
    var answers: [String: Int] = [:]
    var remainingSeconds: Int
    var currentQuestionID: String? = nil
    var scrollRowID: String? = nil
    var expandedCategories: [String] = []
}

/// 同步使用的考试会话元数据；逐题答案单独走 `exam-session-answers` 域做逐题 LWW 合并。
struct ExamSessionMeta: Codable, Equatable, Sendable {
    var remainingSeconds: Int
    var currentQuestionID: String? = nil
    var scrollRowID: String? = nil
    var expandedCategories: [String] = []

    init(
        remainingSeconds: Int,
        currentQuestionID: String? = nil,
        scrollRowID: String? = nil,
        expandedCategories: [String] = []
    ) {
        self.remainingSeconds = remainingSeconds
        self.currentQuestionID = currentQuestionID
        self.scrollRowID = scrollRowID
        self.expandedCategories = expandedCategories
    }
}

extension ExamSessionSnapshot {
    var meta: ExamSessionMeta {
        ExamSessionMeta(
            remainingSeconds: remainingSeconds,
            currentQuestionID: currentQuestionID,
            scrollRowID: scrollRowID,
            expandedCategories: expandedCategories
        )
    }

    init(meta: ExamSessionMeta, answers: [String: Int]) {
        self.answers = answers
        self.remainingSeconds = meta.remainingSeconds
        self.currentQuestionID = meta.currentQuestionID
        self.scrollRowID = meta.scrollRowID
        self.expandedCategories = meta.expandedCategories
    }
}

/// 独立保存考试模式暂停中的会话，键为试卷 ID；退出应用、返回其他界面后再次进入考试时恢复。
@MainActor
final class ExamSessionStore: ObservableObject {
    static let shared = ExamSessionStore()

    @Published private(set) var sessions: [String: ExamSessionSnapshot] = [:]
    /// 备份恢复 / 重置全部数据等外部整体替换时变化，供常驻试卷页丢弃已经过期的本地快照。
    @Published private(set) var generation = UUID()
    /// 每个试卷最近一次被 iCloud 合并结果更新的标记；本机保存不会改变它，供当前活动考试页收敛远端更新。
    @Published private(set) var externalExamRevisions: [String: UUID] = [:]
    private let fileURL: URL
    private let persistenceQueue: DispatchQueue

    init(fileURL: URL? = nil, persistenceQueue: DispatchQueue? = nil) {
        let fm = FileManager.default
        let resolvedURL: URL
        if let fileURL {
            resolvedURL = fileURL
        } else {
            let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
            let dir = support.appendingPathComponent("NihonList", isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            resolvedURL = dir.appendingPathComponent("exam-sessions.json")
        }
        self.fileURL = resolvedURL
        self.persistenceQueue = persistenceQueue ?? DispatchQueue(label: "com.cay.nihonlist.examsessions", qos: .utility)
        try? fm.createDirectory(at: resolvedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: resolvedURL) {
            do {
                sessions = try JSONDecoder().decode([String: ExamSessionSnapshot].self, from: data)
            } catch {
                examSessionLogger.error("读取考试会话失败：\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func session(for examID: String) -> ExamSessionSnapshot? {
        sessions[examID]
    }

    func save(examID: String, snapshot: ExamSessionSnapshot) {
        guard !examID.isEmpty, sessions[examID] != snapshot else { return }
        sessions[examID] = snapshot
        persist()
    }

    func remove(examID: String) {
        guard !examID.isEmpty, sessions.removeValue(forKey: examID) != nil else { return }
        persist()
    }

    func replaceAll(_ newSessions: [String: ExamSessionSnapshot]) {
        let changed = sessions != newSessions
        if changed { sessions = newSessions }
        generation = UUID()
        if changed { persist() }
    }

    /// 应用 iCloud 合并结果：不推进 generation，避免远端更新其他试卷时打断当前正在进行的考试页面。
    /// 仅对实际变化的试卷写入 externalExamRevisions，供当前页按 examID 精确收敛远端更新。
    func applySynced(_ newSessions: [String: ExamSessionSnapshot]) {
        var changedIDs = Set<String>()
        for examID in Set(sessions.keys).union(newSessions.keys) where sessions[examID] != newSessions[examID] {
            changedIDs.insert(examID)
        }
        guard !changedIDs.isEmpty else { return }
        sessions = newSessions
        let token = UUID()
        var revisions = externalExamRevisions
        for examID in changedIDs {
            revisions[examID] = token
        }
        externalExamRevisions = revisions
        persist()
    }

    func removeAll() {
        let changed = !sessions.isEmpty
        if changed { sessions = [:] }
        generation = UUID()
        if changed { persist() }
    }

    /// 等待所有已入队的会话快照写盘完成；用于前后台切换、导出 / 恢复、重置等需要确保落盘的时机。
    /// 不要从 `persistenceQueue` 内部调用，避免串行队列自锁。
    func flushSynchronously() {
        persistenceQueue.sync {}
    }

    /// 在后台串行队列写入快照，避免每答一题都在主线程编码并原子写文件。
    private func persist() {
        let snapshot = sessions
        let fileURL = self.fileURL
        persistenceQueue.async {
            do {
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: fileURL, options: .atomic)
            } catch {
                examSessionLogger.error("保存考试会话失败：\(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

// MARK: - 错题本

/// 某道题在试卷中的上下文（所属大题、阅读文章 / 听力原文、译文，以及听力题对应的逐题音频片段信息）。
struct ExamQuestionContext {
    var sectionTitle: String
    var sectionTitleMarkup: String
    var material: String?
    var materialMarkup: String?
    var materialTranslation: String?
    /// 所属材料块 id：听力题用它定位逐题音频片段 `M_<materialID>.mp3`。
    var materialID: String?
    /// 听力材料的字幕 HTML（含逐句时间轴对应的段落），供逐句同步原文使用。
    var subtitleHTML: String?
}

/// 听力题的音频上下文：逐题片段 id 与字幕原文。
struct ExamAudioContext {
    var materialID: String
    var subtitleHTML: String
}

extension ExamPaper {
    /// 题目所属大题标题与最近的材料（阅读文章 / 听力原文）。
    func context(forQuestionID questionID: String) -> ExamQuestionContext? {
        for section in outline {
            var lastMaterial: ExamMaterial?
            for item in section.items {
                switch item {
                case .material(let material):
                    lastMaterial = material
                case .question(let question) where question.id == questionID:
                    let mt = lastMaterial.flatMap { texts[$0.id] }
                    let materialText = mt.map {
                        [$0.plainTitle, $0.plainSubtitle].filter { !$0.isEmpty }.joined(separator: "\n")
                    }
                    let materialMarkup = lastMaterial.map { m in
                        [m.block.title ?? "", m.block.subtitle ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
                    }
                    let translation = mt?.plainTranslation
                    let subtitleHTML = lastMaterial?.block.subtitle ?? ""
                    return ExamQuestionContext(
                        sectionTitle: examPlainText(section.title),
                        sectionTitleMarkup: section.titleMarkup,
                        material: (materialText ?? "").isEmpty ? nil : materialText,
                        materialMarkup: (materialMarkup ?? "").isEmpty ? nil : materialMarkup,
                        materialTranslation: (translation ?? "").isEmpty ? nil : translation,
                        materialID: lastMaterial?.id,
                        subtitleHTML: subtitleHTML.isEmpty ? nil : subtitleHTML
                    )
                default:
                    break
                }
            }
        }
        return nil
    }

    /// 听力题的逐题音频上下文；非听力题或找不到所属材料时返回 nil。
    func audioContext(forQuestionID questionID: String) -> ExamAudioContext? {
        guard let ctx = context(forQuestionID: questionID), let materialID = ctx.materialID, !materialID.isEmpty else {
            return nil
        }
        return ExamAudioContext(materialID: materialID, subtitleHTML: ctx.subtitleHTML ?? "")
    }
}

/// 错题本 / 收藏本：两本独立并列的本子。
enum WrongBookKind: String, CaseIterable, Identifiable {
    case wrong
    case favorite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wrong: return "错题本"
        case .favorite: return "收藏本"
        }
    }

    var detailTitle: String {
        switch self {
        case .wrong: return "错题详情"
        case .favorite: return "收藏详情"
        }
    }
}

/// 错题本条目：仅收录真题题目，并保存题干、选项、答案与所属材料上下文，便于离线复习与定位。
struct WrongBookEntry: Codable, Hashable, Identifiable {
    /// 唯一键：`exam:<examID>:<questionID>`
    var id: String
    var examID: String?
    var examKey: String?
    var examTitle: String?
    var examTag: String?
    var questionID: String?
    var questionNumber: Int?
    /// 所属板块（文字・語彙 / 文法 / 読解 / 聴解）
    var categoryTitle: String?
    /// 所属大题标题
    var sectionTitle: String?
    /// 所属大题标题原文，供错题本渲染下划线
    var sectionTitleMarkup: String? = nil
    var stem: String?
    /// 带 `<u>` 标记的题干原文，供错题本渲染下划线
    var stemMarkup: String?
    /// 阅读文章或听力原文
    var material: String?
    /// 带 `<u>` 标记的材料原文，供错题本渲染下划线
    var materialMarkup: String? = nil
    var materialTranslation: String?
    var options: [String]?
    /// 带 `<u>` 标记的选项原文，供错题本渲染下划线
    var optionsMarkup: [String]?
    var correctIndex: Int?
    var selectedIndex: Int?
    var analysis: String?
    var source: String
    /// 收藏标记：nil 视为 false（兼容旧数据）。同一题可既是错题又是收藏。
    var isFavorite: Bool? = nil
    /// 听力题逐题音频片段所属材料 id（片段文件名 `M_<materialID>.mp3`）；非听力题或旧数据为 nil。
    var audioMaterialID: String? = nil
    /// 听力材料的字幕 HTML，供详情 / 笔记里展示逐句同步原文。
    var audioSubtitleHTML: String? = nil
    var addedAt: Date

    /// 听力类题目（题面为音频）。
    var isListening: Bool { categoryTitle == ExamCategory.listening.title }

    /// 是否已附带可播放的听力音频上下文。
    var hasAudioContext: Bool { !(audioMaterialID ?? "").isEmpty }

    static func exam(
        exam: ExamIndexEntry,
        question: ExamQuestion,
        paper: ExamPaper,
        selected: Int?,
        source: String,
        isFavorite: Bool = false
    ) -> WrongBookEntry {
        let eid = exam.examID ?? exam.key
        let text = paper.texts[question.id]
        let ctx = paper.context(forQuestionID: question.id)
        let isListening = question.category == .listening
        return WrongBookEntry(
            id: "exam:\(eid):\(question.id)",
            examID: eid,
            examKey: exam.key,
            examTitle: exam.title,
            examTag: exam.tag,
            questionID: question.id,
            questionNumber: question.number,
            categoryTitle: question.category.title,
            sectionTitle: (ctx?.sectionTitle ?? "").isEmpty ? nil : ctx?.sectionTitle,
            sectionTitleMarkup: ctx?.sectionTitleMarkup,
            stem: text?.lineTitle,
            stemMarkup: question.block.title,
            material: ctx?.material,
            materialMarkup: ctx?.materialMarkup,
            materialTranslation: ctx?.materialTranslation,
            options: text?.optionLines,
            optionsMarkup: question.block.options,
            correctIndex: Int(question.block.rightAnswer ?? ""),
            selectedIndex: selected,
            analysis: (text?.plainAnalysis ?? "").isEmpty ? nil : text?.plainAnalysis,
            source: source,
            isFavorite: isFavorite,
            audioMaterialID: isListening ? ctx?.materialID : nil,
            audioSubtitleHTML: isListening ? ctx?.subtitleHTML : nil,
            addedAt: Date()
        )
    }
}

// MARK: - 考试记录与成绩统计

/// 一次完整考试（交卷或时间到）的成绩记录。practice 模式不记录，避免污染考试成绩。
struct ExamRecord: Codable, Hashable, Identifiable {
    var id: String
    var examID: String
    var examKey: String?
    var examTitle: String
    var examTag: String?
    var finishedAt: Date
    /// 实际用时（秒）
    var elapsedSeconds: Int
    var correct: Int
    var answered: Int
    var total: Int
    /// 各板块正确 / 作答 / 总题数，键为 ExamCategory.rawValue
    var categoryStats: [String: ExamCategoryStat]
    /// 交卷时的逐题作答（题目 id → 选项索引），用于从成绩记录回看评卷；旧记录可能没有。
    var answers: [String: Int]? = nil

    var score: Int {
        total > 0 ? Int((Double(correct) / Double(total) * 100).rounded()) : 0
    }

    var accuracy: Double {
        answered > 0 ? Double(correct) / Double(answered) : 0
    }
}

struct ExamCategoryStat: Codable, Hashable {
    var correct: Int
    var answered: Int
    var total: Int

    var accuracy: Double {
        answered > 0 ? Double(correct) / Double(answered) : 0
    }
}
