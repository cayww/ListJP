import Foundation

/// 真题题目笔记对应的题目信息（试卷名、题号、板块、题干），供笔记本列表展示。
struct ExamNoteQuestionInfo {
    let examTitle: String
    let questionNumber: Int?
    let categoryTitle: String?
    let stem: String?
}

/// 题目笔记的完整上下文（题干、材料与译文、选项、答案、解析），供笔记本编写页展示。
struct ExamNoteContext {
    let examTitle: String
    let examTag: String?
    let questionNumber: Int?
    let categoryTitle: String?
    let stemMarkup: String?
    let stem: String
    let material: String?
    let materialTranslation: String?
    let optionsMarkup: [String]
    let options: [String]
    let correctIndex: Int?
    let selectedIndex: Int?
    let analysis: String?

    var isListening: Bool { categoryTitle == ExamCategory.listening.title }
}

/// 从笔记键解析真题题目信息：优先用错题本/收藏本已存条目，否则读取本地已缓存试卷。
enum ExamNoteResolver {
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
        let items: [String]?
    }

    private static var paperCache: [String: PaperLite] = [:]
    private static var fullPaperCache: [String: ExamPaper] = [:]

    static func clearCache() {
        paperCache.removeAll()
        fullPaperCache.removeAll()
    }

    /// 兼容 `exam:<examID>:<questionID>` 与旧键名 `exam:exam:<examID>:<questionID>`。
    static func parseKey(_ key: String) -> (examID: String, questionID: String)? {
        let parts = key.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.first == "exam", parts.count >= 3 else { return nil }
        var comps = Array(parts.dropFirst())
        if comps.first == "exam", comps.count >= 3 { comps.removeFirst() }
        guard comps.count >= 2 else { return nil }
        let examID = comps[0]
        let questionID = comps[1...].joined(separator: ":")
        guard !examID.isEmpty, !questionID.isEmpty else { return nil }
        return (examID, questionID)
    }

    @MainActor
    static func resolve(noteKey: String, store: AppStore) -> ExamNoteQuestionInfo? {
        guard let (examID, questionID) = parseKey(noteKey) else { return nil }
        let exam = ExamStore.shared.allExams.first { ($0.examID ?? "") == examID || $0.key == examID }
        let entry = store.wrongBookEntries().first { $0.id == noteKey }
        let examTitle = entry?.examTitle ?? exam?.title ?? "真题题目"
        if let entry, entry.questionNumber != nil || !(entry.stem ?? "").isEmpty {
            return ExamNoteQuestionInfo(
                examTitle: examTitle,
                questionNumber: entry.questionNumber,
                categoryTitle: entry.categoryTitle,
                stem: entry.stem
            )
        }
        guard let paper = loadPaper(examID: examID),
              let found = findQuestion(in: paper, questionID: questionID) else {
            return ExamNoteQuestionInfo(examTitle: examTitle, questionNumber: nil, categoryTitle: nil, stem: nil)
        }
        let stem = examSingleLine(found.block.title ?? "")
        return ExamNoteQuestionInfo(
            examTitle: examTitle,
            questionNumber: found.number,
            categoryTitle: found.category.title,
            stem: stem.isEmpty ? nil : stem
        )
    }

    /// 编写页完整上下文：错题 / 收藏条目优先，否则解码本地已缓存试卷。
    @MainActor
    static func resolveContext(
        noteKey: String,
        store: AppStore,
        selectedOverride: Int? = nil
    ) -> ExamNoteContext? {
        guard let (examID, questionID) = parseKey(noteKey) else { return nil }
        let exam = ExamStore.shared.allExams.first { ($0.examID ?? "") == examID || $0.key == examID }
        let progressAnswer = ExamProgressStore.shared.answer(examID: examID, questionID: questionID)
        if let entry = store.wrongBookEntries().first(where: { $0.id == noteKey }) {
            let options = entry.options ?? []
            let markup = entry.optionsMarkup ?? options
            return ExamNoteContext(
                examTitle: entry.examTitle ?? exam?.title ?? "真题题目",
                examTag: entry.examTag ?? exam?.tag,
                questionNumber: entry.questionNumber,
                categoryTitle: entry.categoryTitle,
                stemMarkup: entry.stemMarkup,
                stem: entry.stem ?? "",
                material: entry.material,
                materialTranslation: entry.materialTranslation,
                optionsMarkup: markup,
                options: options,
                correctIndex: entry.correctIndex,
                selectedIndex: selectedOverride ?? entry.selectedIndex ?? progressAnswer,
                analysis: entry.analysis
            )
        }
        guard let paper = loadFullPaper(examID: examID),
              let found = findFullQuestion(in: paper, questionID: questionID) else { return nil }
        let q = found.question
        let text = paper.texts[q.id]
        let ctx = paper.context(forQuestionID: q.id)
        let plainOptions = text?.optionLines ?? (q.block.options ?? []).map { examSingleLine($0) }
        let rawOptions = q.block.options ?? plainOptions
        let analysis = text?.plainAnalysis ?? ""
        return ExamNoteContext(
            examTitle: exam?.title ?? "真题题目",
            examTag: exam?.tag,
            questionNumber: q.number,
            categoryTitle: found.category.title,
            stemMarkup: q.block.title,
            stem: text?.lineTitle ?? "",
            material: ctx?.material,
            materialTranslation: ctx?.materialTranslation,
            optionsMarkup: rawOptions,
            options: plainOptions,
            correctIndex: Int(q.block.rightAnswer ?? ""),
            selectedIndex: selectedOverride ?? progressAnswer,
            analysis: analysis.isEmpty ? nil : analysis
        )
    }

    private static func loadPaper(examID: String) -> PaperLite? {
        if let cached = paperCache[examID] { return cached }
        let url = ExamPaperLoader.cachedURL(examID: examID)
        guard let data = try? Data(contentsOf: url),
              let paper = try? JSONDecoder().decode(PaperLite.self, from: data) else { return nil }
        if paperCache.count >= 32 { paperCache.removeAll() }
        paperCache[examID] = paper
        return paper
    }

    private static func loadFullPaper(examID: String) -> ExamPaper? {
        if let cached = fullPaperCache[examID] { return cached }
        let url = ExamPaperLoader.cachedURL(examID: examID)
        guard let data = try? Data(contentsOf: url),
              let paper = try? JSONDecoder().decode(ExamPaper.self, from: data) else { return nil }
        if fullPaperCache.count >= 4 { fullPaperCache.removeAll() }
        fullPaperCache[examID] = paper
        return paper
    }

    private static func findFullQuestion(
        in paper: ExamPaper,
        questionID: String
    ) -> (number: Int, category: ExamCategory, question: ExamQuestion)? {
        for section in paper.outline {
            for item in section.items {
                if case .question(let q) = item, q.id == questionID {
                    return (q.number, section.category, q)
                }
            }
        }
        return nil
    }

    /// 与搜索索引相同的顺序推导题号与所属板块。
    private static func findQuestion(
        in paper: PaperLite,
        questionID: String
    ) -> (number: Int, category: ExamCategory, block: BlockLite)? {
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
                        if child.objectId == questionID { return (number, category, child) }
                    } else if child.dataType == 21 {
                        for qid in child.items ?? [] {
                            guard let q = byID[qid], q.dataType == 22 else { continue }
                            number += 1
                            if q.objectId == questionID { return (number, category, q) }
                        }
                    }
                }
            }
        }
        return nil
    }
}
