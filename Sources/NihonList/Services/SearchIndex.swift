import Foundation

/// 例句搜索命中：来自单词例句或语法例句。
struct ExampleHit: Identifiable, Hashable {
    var id: String
    /// "单词" / "语法"
    var source: String
    var sourceID: String
    var title: String
    var level: String
    var jp: String
    var zh: String
    var reading: String?

    var haystack: String {
        "\(jp) \(zh) \(reading ?? "") \(title)".lowercased()
    }
}

/// 阅读精读文章：来自本地已缓存试卷的阅读板块材料。
struct ReadingPassage: Identifiable, Hashable {
    var id: String
    var examID: String
    var examTitle: String
    var examTag: String?
    var title: String
    var body: String
    var translation: String

    /// 用于精读的正文（优先文章正文，回退到标题）
    var content: String { body.isEmpty ? title : body }
}

/// 真题题目搜索命中：来自本地已缓存的试卷。
struct ExamQuestionHit: Identifiable, Hashable {
    var id: String
    var examID: String
    var examTitle: String
    var examTag: String?
    var questionNumber: Int
    var categoryTitle: String
    var stem: String
    var options: [String]
    var analysis: String
    var correctIndex: Int?

    var haystack: String {
        ([stem, analysis, categoryTitle] + options).joined(separator: " ").lowercased()
    }
}

/// 本地搜索索引：例句（词库 + 语法库）与真题题目（已缓存试卷）。
/// 全部在内存中按需构建，不额外落盘；切库时按库标识自动重建。
enum SearchIndex {
    static func tokens(from query: String) -> [String] {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    // MARK: 例句

    private static var exampleCacheKey: String = ""
    private static var exampleCache: [ExampleHit] = []

    static func allExamples() -> [ExampleHit] {
        let key = "\(VocabStore.shared.library.rawValue)|\(GrammarStore.shared.library.rawValue)"
        if key == exampleCacheKey && !exampleCache.isEmpty { return exampleCache }
        exampleCacheKey = key
        var hits: [ExampleHit] = []

        for word in VocabStore.shared.words {
            for (idx, s) in (word.s ?? []).enumerated() {
                let jp = s.j.trimmingCharacters(in: .whitespacesAndNewlines)
                let zh = s.z.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !jp.isEmpty || !zh.isEmpty else { continue }
                hits.append(ExampleHit(
                    id: "word:\(word.id):\(idx)",
                    source: "单词",
                    sourceID: word.id,
                    title: word.w,
                    level: word.l,
                    jp: jp,
                    zh: zh,
                    reading: s.r
                ))
            }
        }

        var seenGrammarID = Set<String>()
        for point in GrammarStore.shared.allItemsAcrossLibraries {
            guard seenGrammarID.insert(point.id).inserted else { continue }
            for (si, sense) in point.senses.enumerated() {
                for (ei, ex) in sense.examples.enumerated() {
                    // 清理 <hi> 高亮标签与对白前缀中的换行，避免污染搜索结果
                    let jp = ex.jp.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let zh = ex.zh.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !jp.isEmpty || !zh.isEmpty else { continue }
                    hits.append(ExampleHit(
                        id: "grammar:\(point.id):\(si):\(ei)",
                        source: "语法",
                        sourceID: point.id,
                        title: point.pattern,
                        level: point.level,
                        jp: jp,
                        zh: zh,
                        reading: ex.r
                    ))
                }
            }
        }

        exampleCache = hits
        return hits
    }

    static func searchExamples(_ query: String, limit: Int = 200) -> [ExampleHit] {
        let toks = tokens(from: query)
        guard !toks.isEmpty else { return [] }
        return allExamples().filter { hit in
            toks.allSatisfy { hit.haystack.contains($0) }
        }.prefix(limit).map { $0 }
    }

    // MARK: 真题题目

    private static var questionCache: [ExamQuestionHit]? = nil

    static func allExamQuestions(forceReload: Bool = false) -> [ExamQuestionHit] {
        if let cached = questionCache, !forceReload { return cached }
        var hits: [ExamQuestionHit] = []
        for exam in ExamStore.shared.allExams {
            guard let examID = exam.examID, !examID.isEmpty else { continue }
            let url = ExamPaperLoader.cachedURL(examID: examID)
            guard let data = try? Data(contentsOf: url),
                  let paper = try? JSONDecoder().decode(ExamPaper.self, from: data) else { continue }
            for section in paper.outline {
                for item in section.items {
                    guard case .question(let q) = item else { continue }
                    let text = paper.texts[q.id]
                    let stem = text?.lineTitle ?? ""
                    let options = text?.optionLines ?? []
                    let analysis = text?.plainAnalysis ?? ""
                    guard !stem.isEmpty || !options.isEmpty || !analysis.isEmpty else { continue }
                    hits.append(ExamQuestionHit(
                        id: "\(examID):\(q.id)",
                        examID: examID,
                        examTitle: exam.title,
                        examTag: exam.tag,
                        questionNumber: q.number,
                        categoryTitle: q.category.title,
                        stem: stem,
                        options: options,
                        analysis: analysis,
                        correctIndex: Int(q.block.rightAnswer ?? "")
                    ))
                }
            }
        }
        questionCache = hits
        return hits
    }

    static func searchExamQuestions(_ query: String, limit: Int = 150) -> [ExamQuestionHit] {
        let toks = tokens(from: query)
        guard !toks.isEmpty else { return [] }
        return allExamQuestions().filter { hit in
            toks.allSatisfy { hit.haystack.contains($0) }
        }.prefix(limit).map { $0 }
    }

    static func invalidateExamQuestions() {
        questionCache = nil
    }

    // MARK: 阅读精读材料

    private static var passageCache: [ReadingPassage]? = nil

    static func allReadingPassages(forceReload: Bool = false) -> [ReadingPassage] {
        if let cached = passageCache, !forceReload { return cached }
        var out: [ReadingPassage] = []
        for exam in ExamStore.shared.allExams {
            guard let examID = exam.examID, !examID.isEmpty else { continue }
            let url = ExamPaperLoader.cachedURL(examID: examID)
            guard let data = try? Data(contentsOf: url),
                  let paper = try? JSONDecoder().decode(ExamPaper.self, from: data) else { continue }
            for section in paper.outline where section.category == .reading {
                for item in section.items {
                    guard case .material(let m) = item else { continue }
                    let text = paper.texts[m.id]
                    let title = text?.plainTitle ?? ""
                    let body = text?.plainSubtitle ?? ""
                    let translation = text?.plainTranslation ?? ""
                    let content = body.isEmpty ? title : (title.isEmpty ? body : title + "\n" + body)
                    guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    out.append(ReadingPassage(
                        id: "\(examID):\(m.id)",
                        examID: examID,
                        examTitle: exam.title,
                        examTag: exam.tag,
                        title: title.isEmpty ? section.title : title,
                        body: content,
                        translation: translation
                    ))
                }
            }
        }
        passageCache = out
        return out
    }
}
