import Foundation
import Combine

/// 例句搜索命中：来自单词例句或语法例句。
struct ExampleHit: Identifiable, Hashable {
    let id: String
    /// "单词" / "语法"
    let source: String
    let sourceID: String
    let title: String
    let level: String
    let jp: String
    let zh: String
    let reading: String?
    /// 预计算的小写检索串，避免每次按键都重新拼字符串。
    let searchText: String

    init(id: String, source: String, sourceID: String, title: String, level: String, jp: String, zh: String, reading: String?) {
        self.id = id
        self.source = source
        self.sourceID = sourceID
        self.title = title
        self.level = level
        self.jp = jp
        self.zh = zh
        self.reading = reading
        self.searchText = SearchTextNormalizer.normalize("\(jp) \(zh) \(reading ?? "") \(title)")
    }
}

/// 真题题目搜索命中：来自本地已缓存的试卷。
struct ExamQuestionHit: Identifiable, Hashable {
    let id: String
    let examID: String
    let examTitle: String
    let examTag: String?
    let questionNumber: Int
    let categoryTitle: String
    let stem: String
    let stemMarkup: String?
    let options: [String]
    let optionsMarkup: [String]?
    let analysis: String
    let correctIndex: Int?
    let searchText: String

    init(
        id: String,
        examID: String,
        examTitle: String,
        examTag: String?,
        questionNumber: Int,
        categoryTitle: String,
        stem: String,
        options: [String],
        analysis: String,
        correctIndex: Int?,
        stemMarkup: String? = nil,
        optionsMarkup: [String]? = nil
    ) {
        self.id = id
        self.examID = examID
        self.examTitle = examTitle
        self.examTag = examTag
        self.questionNumber = questionNumber
        self.categoryTitle = categoryTitle
        self.stem = stem
        self.stemMarkup = stemMarkup
        self.options = options
        self.optionsMarkup = optionsMarkup
        self.analysis = analysis
        self.correctIndex = correctIndex
        self.searchText = SearchTextNormalizer.normalize(([stem, analysis, categoryTitle] + options).joined(separator: " "))
    }
}

/// 已缓存试卷的本地索引。
struct ExamSearchIndex {
    let questions: [ExamQuestionHit]
    let cachedPaperCount: Int
}

/// 本地搜索索引构建与过滤：纯函数，不触碰界面状态，可在后台线程执行。
enum SearchIndex {
    static func tokens(from query: String) -> [String] {
        SearchTextNormalizer.normalize(query.trimmingCharacters(in: .whitespacesAndNewlines))
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    // MARK: 例句

    static func buildExamples(words: [VocabWord], points: [GrammarPoint]) -> [ExampleHit] {
        var hits: [ExampleHit] = []
        hits.reserveCapacity(words.count * 2 + points.count * 3)

        for word in words {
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

        for point in points {
            for (si, sense) in point.senses.enumerated() {
                for (ei, ex) in sense.examples.enumerated() {
                    // 清理 <hi> 高亮标签，避免污染搜索结果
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
        return hits
    }

    static func filterExamples(_ query: String, in hits: [ExampleHit], source: String? = nil, limit: Int = 200) -> [ExampleHit] {
        let toks = tokens(from: query)
        guard !toks.isEmpty else { return [] }
        var out: [ExampleHit] = []
        out.reserveCapacity(min(limit, 64))
        for hit in hits {
            if let source, hit.source != source { continue }
            guard toks.allSatisfy({ hit.searchText.contains($0) }) else { continue }
            out.append(hit)
            if out.count >= limit { break }
        }
        return out
    }

    // MARK: 真题题目 / 阅读文章

    /// 轻量试卷结构：只解出检索与展示需要的字段，不构建 AttributedString 与完整大纲，
    /// 避免为几十万字的长文试卷做多余计算。
    private struct PaperLite: Decodable {
        let blocks: [BlockLite]

        enum CodingKeys: String, CodingKey {
            case blocks = "671"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            blocks = (try? c.decode([BlockLite].self, forKey: .blocks)) ?? []
        }
    }

    private struct BlockLite: Decodable {
        let objectId: String?
        let dataType: Int?
        let questionType: Int?
        let index: Int?
        let title: String?
        let subtitle: String?
        let analysis: String?
        let options: [String]?
        let rightAnswer: String?
        let items: [String]?
    }

    static func buildExamIndex(exams: [ExamIndexEntry]) -> ExamSearchIndex {
        var questions: [ExamQuestionHit] = []
        var paperCount = 0

        for exam in exams {
            guard let examID = exam.examID, !examID.isEmpty else { continue }
            let url = ExamPaperLoader.cachedURL(examID: examID)
            guard let data = try? Data(contentsOf: url),
                  let paper = try? JSONDecoder().decode(PaperLite.self, from: data) else { continue }
            paperCount += 1

            var byID: [String: BlockLite] = [:]
            byID.reserveCapacity(paper.blocks.count)
            for block in paper.blocks {
                if let oid = block.objectId, !oid.isEmpty { byID[oid] = block }
            }
            let headers = paper.blocks.filter { $0.dataType == 20 }
            var number = 0

            for category in ExamCategory.allCases {
                let catHeaders = headers
                    .filter { ExamCategory.from(questionType: $0.questionType) == category }
                    .sorted { ($0.index ?? 0) < ($1.index ?? 0) }
                for header in catHeaders {
                    for childID in header.items ?? [] {
                        guard let child = byID[childID] else { continue }
                        if child.dataType == 22 {
                            number += 1
                            appendQuestion(
                                child, number: number, category: category,
                                exam: exam, examID: examID, to: &questions
                            )
                        } else if child.dataType == 21 {
                            for qid in child.items ?? [] {
                                guard let q = byID[qid], q.dataType == 22 else { continue }
                                number += 1
                                appendQuestion(
                                    q, number: number, category: category,
                                    exam: exam, examID: examID, to: &questions
                                )
                            }
                        }
                    }
                }
            }
        }
        return ExamSearchIndex(questions: questions, cachedPaperCount: paperCount)
    }

    private static func appendQuestion(
        _ block: BlockLite,
        number: Int,
        category: ExamCategory,
        exam: ExamIndexEntry,
        examID: String,
        to questions: inout [ExamQuestionHit]
    ) {
        let stem = examSingleLine(block.title ?? "")
        let options = (block.options ?? []).map { examSingleLine($0) }
        let analysis = examPlainText(block.analysis ?? "")
        guard !stem.isEmpty || !options.isEmpty || !analysis.isEmpty else { return }
        questions.append(ExamQuestionHit(
            id: "\(examID):\(block.objectId ?? "")",
            examID: examID,
            examTitle: exam.title,
            examTag: exam.tag,
            questionNumber: number,
            categoryTitle: category.title,
            stem: stem,
            options: options,
            analysis: analysis,
            correctIndex: Int(block.rightAnswer ?? ""),
            stemMarkup: block.title,
            optionsMarkup: block.options
        ))
    }

    static func filterExamQuestions(_ query: String, in hits: [ExamQuestionHit], level: String? = nil, limit: Int = 150) -> [ExamQuestionHit] {
        let toks = tokens(from: query)
        guard !toks.isEmpty else { return [] }
        var out: [ExamQuestionHit] = []
        out.reserveCapacity(min(limit, 64))
        for hit in hits {
            if let level, (hit.examTag ?? "") != level { continue }
            guard toks.allSatisfy({ hit.searchText.contains($0) }) else { continue }
            out.append(hit)
            if out.count >= limit { break }
        }
        return out
    }
}

/// 索引持有者：在后台线程构建，主线程发布，界面切换与按键不再被磁盘解码阻塞。
final class SearchIndexStore: ObservableObject {
    static let shared = SearchIndexStore()

    @Published private(set) var examples: [ExampleHit] = []
    @Published private(set) var examplesLoaded = false
    @Published private(set) var examIndex: ExamSearchIndex? = nil
    @Published private(set) var examIndexLoading = false
    /// 新增或清除缓存试卷时递增，触发界面重新加载。
    @Published private(set) var examIndexVersion = 0

    private var examplesKey = ""
    private var loadingKey = ""
    private var examplesLoading = false

    private init() {}

    private var libraryKey: String {
        "\(VocabStore.shared.library.rawValue)|\(GrammarStore.shared.library.rawValue)"
    }

    @MainActor
    func loadExamples() async {
        let key = libraryKey
        if examplesLoaded && examplesKey == key { return }
        if examplesLoading && loadingKey == key { return }
        examplesLoading = true
        loadingKey = key
        let words = VocabStore.shared.words
        let points = GrammarStore.shared.items
        let built = await Task.detached(priority: .userInitiated) {
            SearchIndex.buildExamples(words: words, points: points)
        }.value
        // 构建期间切换了词库：交给新的加载任务
        guard key == libraryKey else { return }
        examples = built
        examplesKey = key
        examplesLoaded = true
        examplesLoading = false
    }

    @MainActor
    func loadExamIndex() async {
        if examIndex != nil || examIndexLoading { return }
        examIndexLoading = true
        let version = examIndexVersion
        let exams = ExamStore.shared.allExams
        let built = await Task.detached(priority: .userInitiated) {
            SearchIndex.buildExamIndex(exams: exams)
        }.value
        guard version == examIndexVersion else { return }
        examIndex = built
        examIndexLoading = false
    }

    @MainActor
    func invalidateExamIndex() {
        examIndexVersion += 1
        examIndex = nil
        examIndexLoading = false
    }
}
