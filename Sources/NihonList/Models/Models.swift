import Foundation

// MARK: - Vocabulary (decoded from Resources/vocab.json, extracted from the CC BY-NC 4.0 deck)

struct Sentence: Codable, Hashable {
    var t: String?
    var j: String
    var r: String?
    var z: String
}

struct VocabWord: Codable, Identifiable, Hashable {
    var id: String
    var w: String
    var k: String
    var m: String
    var l: String
    var a: String?
    var p: String?
    var n: String?
    var f: String?
    var t: [String]?
    var s: [Sentence]?
    var o: String?
    /// 词频排名（1 = 最高频；来自 gokan-dataset 词频索引，未匹配到的词为 nil）。
    var fr: Int? = nil
}

struct VocabFile: Codable {
    var version: Int
    var levels: [String]
    var count: Int
    var words: [VocabWord]
}

/// 词汇精选合集：来自开源项目 Kotoba（MIT）JLPT 阅读题库的本地匹配 id 集合。
struct VocabCollection: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var note: String
    var ids: [String]
}

struct VocabCollectionFile: Codable {
    var version: Int
    /// 新版内置合集文件不含来源字段，保持可选以兼容。
    var source: String?
    var collections: [VocabCollection]
}

enum JLPTLevel: String, Codable, CaseIterable, Identifiable {
    case n5 = "N5"
    case n4 = "N4"
    case n3 = "N3"
    case n2 = "N2"
    case n1 = "N1"
    /// 未标注级别的通用词（`vocab.json` 中 `l == ""`）。
    case unleveled = ""

    var id: String { rawValue.isEmpty ? "unleveled" : rawValue }

    var title: String {
        switch self {
        case .n5: return "JLPT N5"
        case .n4: return "JLPT N4"
        case .n3: return "JLPT N3"
        case .n2: return "JLPT N2"
        case .n1: return "JLPT N1"
        case .unleveled: return "其他词汇"
        }
    }

    var subtitle: String {
        switch self {
        case .n5: return "入门 · 基础词汇"
        case .n4: return "初级 · 日常词汇"
        case .n3: return "中级 · 进阶词汇"
        case .n2: return "中高级 · 实用词汇"
        case .n1: return "高级 · 综合词汇"
        case .unleveled: return "绿宝书 / 白宝书等 · 未标 JLPT 级别"
        }
    }

    var wordCount: Int { VocabStore.shared.words(for: self).count }
}

/// 内置词库版本：标准（原版 10,654 词）与扩展（50,672 词，含未分级）。
enum VocabLibrary: String, CaseIterable, Identifiable {
    case standard
    case extended

    var id: String { rawValue }

    var title: String {
        self == .standard ? "标准词库" : "扩展词库"
    }

    var detail: String {
        self == .standard ? "10,654 词 · N5–N1" : "50,672 词 · N5–N1 与扩展词书"
    }

    var vocabResource: String {
        self == .standard ? "vocab" : "vocab_ext"
    }

    var collectionsResource: String {
        self == .standard ? "vocab_collections" : "vocab_collections_ext"
    }

    var levels: [JLPTLevel] {
        self == .standard ? [.n5, .n4, .n3, .n2, .n1] : [.n5, .n4, .n3, .n2, .n1, .unleveled]
    }

    /// 计划键前缀：标准库沿用旧键（`N5` / `collection:…`），扩展库加 `ext:` 前缀避免冲突。
    var planKeyPrefix: String {
        self == .standard ? "" : "ext:"
    }
}

/// 内置语法库版本：标准（1,335 条）与扩展（3,319 条，含未分级）。
enum GrammarLibrary: String, CaseIterable, Identifiable {
    case standard
    case extended

    var id: String { rawValue }

    var title: String {
        self == .standard ? "标准语法库" : "扩展语法库"
    }

    var detail: String {
        self == .standard ? "1,335 条 · N5–N1" : "3,319 条 · N5–N1 与扩展词书"
    }

    var grammarResource: String {
        self == .standard ? "grammar" : "grammar_ext"
    }

    var levels: [String] {
        self == .standard ? ["N5", "N4", "N3", "N2", "N1"] : ["N5", "N4", "N3", "N2", "N1", GrammarStore.unleveledTag]
    }

    var planKeyPrefix: String {
        self == .standard ? "" : "ext:"
    }
}

// MARK: - Plan & progress models

enum StudyMode: String, CaseIterable, Identifiable, Hashable {
    case words
    case grammar
    case exam

    var id: String { rawValue }

    var title: String {
        switch self {
        case .words: return "单词"
        case .grammar: return "语法"
        case .exam: return "真题"
        }
    }
}

enum DisplayMode: String, Codable, CaseIterable, Identifiable {
    case bilingual
    case japaneseOnly
    case chineseOnly

    var id: String { rawValue }
    var title: String {
        switch self {
        case .bilingual: return "双语"
        case .japaneseOnly: return "只显示日语"
        case .chineseOnly: return "只显示中文"
        }
    }
}

enum SingleStyle: String, Codable, CaseIterable, Identifiable {
    case slide
    case hidden

    var id: String { rawValue }
    var title: String {
        switch self {
        case .slide: return "侧滑样式"
        case .hidden: return "隐藏样式"
        }
    }
}

/// 记语法行点击行为：与记单词的 TapBehavior 完全对齐（发音即系统 TTS 朗读句型），按左右半区区分。
/// 点按不展开详情，展开详情统一走长按。
enum GrammarTapBehavior: String, Codable, CaseIterable, Identifiable {
    case `default`
    case leftSpeakOnly
    case rightSpeakOnly
    case speakOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .default: return "默认（不熟 +1）"
        case .leftSpeakOnly: return "左侧仅发音"
        case .rightSpeakOnly: return "右侧仅发音"
        case .speakOnly: return "仅发音"
        }
    }

    var detail: String {
        switch self {
        case .default:
            return "点任意位置：朗读句型，并让「不熟次数」加 1"
        case .leftSpeakOnly:
            return "点左侧仅朗读句型；点右侧朗读句型，并让「不熟次数」加 1"
        case .rightSpeakOnly:
            return "点右侧仅朗读句型；点左侧朗读句型，并让「不熟次数」加 1"
        case .speakOnly:
            return "点任意位置仅朗读句型，不改变「不熟次数」"
        }
    }
}

enum TapBehavior: String, Codable, CaseIterable, Identifiable {
    case `default`
    case leftSpeakOnly
    case rightSpeakOnly
    case speakOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .default: return "默认（不熟 +1）"
        case .leftSpeakOnly: return "左侧仅发音"
        case .rightSpeakOnly: return "右侧仅发音"
        case .speakOnly: return "仅发音"
        }
    }

    var detail: String {
        switch self {
        case .default:
            return "点任意位置：发音，并让「不会程度」加 1"
        case .leftSpeakOnly:
            return "点左侧仅发音；点右侧发音，并让「不会程度」加 1"
        case .rightSpeakOnly:
            return "点右侧仅发音；点左侧发音，并让「不会程度」加 1"
        case .speakOnly:
            return "点任意位置仅发音，不改变「不会程度」"
        }
    }
}

enum SortMode: String, Codable, CaseIterable, Identifiable {
    case initial
    case frequency
    case alphabetical
    case random
    case hardFirst

    var id: String { rawValue }

    func title(sequential: Bool) -> String {
        switch self {
        case .initial: return sequential ? "初始排列" : "初始排列"
        case .frequency: return "高频优先"
        case .alphabetical: return "按假名排序"
        case .random: return "随机打乱"
        case .hardFirst: return "不会的词排在前面"
        }
    }
}

struct OnlineDictionary: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var url: String
    var enabled: Bool
    var builtin: Bool
}

struct AppSettings: Codable, Equatable {
    var tapBehavior: TapBehavior = .default
    var singleStyle: SingleStyle = .slide
    var displayMode: DisplayMode = .bilingual
    var speechRate: Double = 0.45
    var playMeaningInDictation: Bool = false
    var dictionaries: [OnlineDictionary] = AppSettings.defaultDictionaries
    var reminderEnabled: Bool = false
    var reminderHour: Int = 20
    var reminderMinute: Int = 0
    var autoBackupEnabled: Bool = true
    var aiEndpoint: String = "https://api.deepseek.com/chat/completions"
    var aiModel: String = "deepseek-chat"
    /// 主界面上次所在模式（记单词 / 记语法）。
    var studyModeRaw: String? = nil
    /// 内置词库版本（标准 / 扩展）；nil 表示标准。
    var vocabLibraryRaw: String? = nil
    /// 内置语法库版本（标准 / 扩展）；nil 表示标准。
    var grammarLibraryRaw: String? = nil
    /// 记语法：进入时默认选中的级别（全部 / N1…N5）。
    var grammarDefaultLevelRaw: String? = nil
    /// 记语法：列表显示模式（双语 / 只显示日语 / 只显示中文），默认双语。
    var grammarDisplayModeRaw: String? = nil
    /// 记语法：单击语法行的行为，默认「不熟次数 +1」。
    var grammarTapBehaviorRaw: String? = nil
    /// 听写设置（可选字段兼容旧 state.json）。
    var dictationRepeatCount: Int? = nil
    var dictationInterval: Double? = nil
    var dictationAutoNext: Bool? = nil
    var dictationLoopPlaylist: Bool? = nil
    var dictationContentModeRaw: String? = nil
    /// 桌面图标角标（显示今日剩余学习任务组数）；nil 默认关闭。
    var appBadgeEnabled: Bool? = nil

    /// 当前生效的 AI 服务商（按接口域名自动识别）。
    var aiProvider: AIProvider {
        AIProvider.matching(endpoint: aiEndpoint) ?? .custom
    }

    static let defaultDictionaries: [OnlineDictionary] = [
        OnlineDictionary(id: "youdao", name: "有道日语词典", url: "https://dict.youdao.com/result?word=@word@&lang=ja", enabled: true, builtin: true),
        OnlineDictionary(id: "weblio", name: "Weblio 日中中日", url: "https://cjjc.weblio.jp/content/@word@", enabled: true, builtin: true),
        OnlineDictionary(id: "weblio-jp", name: "Weblio 国語辞典", url: "https://www.weblio.jp/content/@word@", enabled: true, builtin: true),
        OnlineDictionary(id: "jisho", name: "Jisho", url: "https://jisho.org/search/@word@", enabled: true, builtin: true),
        OnlineDictionary(id: "takoboto", name: "Takoboto", url: "https://takoboto.jp/?q=@word@", enabled: false, builtin: true),
        OnlineDictionary(id: "bing", name: "必应搜索", url: "https://cn.bing.com/search?q=@word@", enabled: false, builtin: true),
    ]
}

extension AppSettings {
    var vocabLibrary: VocabLibrary {
        if let raw = vocabLibraryRaw, let lib = VocabLibrary(rawValue: raw) { return lib }
        return .standard
    }

    var grammarLibrary: GrammarLibrary {
        if let raw = grammarLibraryRaw, let lib = GrammarLibrary(rawValue: raw) { return lib }
        return .standard
    }

    var grammarDefaultLevel: String {
        if let raw = grammarDefaultLevelRaw,
           raw == GrammarStore.allLevelTag || GrammarStore.shared.levels.contains(raw) {
            return raw
        }
        return GrammarStore.allLevelTag
    }

    var grammarDisplayMode: DisplayMode {
        if let raw = grammarDisplayModeRaw, let mode = DisplayMode(rawValue: raw) {
            return mode
        }
        return .bilingual
    }

    var dictationRepeatCountValue: Int { dictationRepeatCount ?? 2 }

    var dictationIntervalValue: Double { dictationInterval ?? 1.0 }

    var dictationAutoNextValue: Bool { dictationAutoNext ?? true }

    var dictationLoopPlaylistValue: Bool { dictationLoopPlaylist ?? true }

    var dictationContentMode: DisplayMode {
        if let raw = dictationContentModeRaw, let mode = DisplayMode(rawValue: raw) {
            return mode
        }
        return .chineseOnly
    }

    var appBadgeEnabledValue: Bool { appBadgeEnabled ?? false }

    var grammarTapBehavior: GrammarTapBehavior {
        if let raw = grammarTapBehaviorRaw, let behavior = GrammarTapBehavior(rawValue: raw) {
            return behavior
        }
        return .default
    }
}

struct WordState: Codable, Equatable {
    var hardness: Int = 0
    var starredAt: Date?
    var meaningOverride: String?
}

struct PlanConfig: Codable, Equatable {
    static let defaultReviewOffsets = [15, 7, 4, 2, 1]

    var level: JLPTLevel
    var totalLists: Int
    var sequential: Bool
    var seed: UInt64
    var createdAt: Date
    /// 可选：自定义复习间隔（相对初次记忆的天数），nil 使用默认 15/7/4/2/1。
    var customReviewOffsets: [Int]? = nil
    /// 可选：词书 / 精选合集 ID；为 nil 表示按 JLPT 级别划分。
    var collectionID: String? = nil
    /// 可选：内置词库版本（nil 表示标准词库，兼容旧数据）。
    var libraryRaw: String? = nil

    var library: VocabLibrary {
        if let raw = libraryRaw, let lib = VocabLibrary(rawValue: raw) { return lib }
        return .standard
    }

    var effectiveReviewOffsets: [Int] {
        let list = (customReviewOffsets ?? PlanConfig.defaultReviewOffsets).filter { $0 > 0 }
        return list.isEmpty ? PlanConfig.defaultReviewOffsets : list
    }
}

struct PlanProgress: Codable, Equatable {
    var config: PlanConfig
    var lists: [[String]]
    var dayDone: [String: [String]]
    var known: [String: [String]]
    var currentDay: Int
    var sortMode: SortMode
    var shuffleSeed: UInt64
    /// 可选：计划开始日期（yyyy-MM-dd）；晚于今天时表示计划延后到该日开始显示。nil 表示立即开始。
    var startDate: String? = nil
}

/// 每日学习记录，用于打卡日历与统计。
struct StudyDayRecord: Codable, Equatable {
    var learned: Int = 0
    var reviewed: Int = 0
    var quizCorrect: Int = 0
    var quizTotal: Int = 0
    /// 单词 / 语法测试分项（可选字段，兼容旧 state.json；旧记录统一归入单词测试）。
    var wordQuizCorrect: Int? = nil
    var wordQuizTotal: Int? = nil
    var grammarQuizCorrect: Int? = nil
    var grammarQuizTotal: Int? = nil
    /// 语法记忆 / 复习条数（可选以兼容旧 state.json）。
    var grammarLearned: Int? = nil
    var grammarReviewed: Int? = nil
    /// 当日打卡是否成功：当天该模式的全部任务（新学 + 当天所有复习）都完成才为 true。
    /// 只要当天产生过学习或测试记录就会先置为 false；nil 表示旧版记录，统计时回退到按学习量判断。
    var wordCheckedIn: Bool? = nil
    var grammarCheckedIn: Bool? = nil
    /// 当日打卡成功对应的计划键（可能一天内先后打卡多个计划，因此用数组）；旧数据为空。
    var wordCheckedPlanKeys: [String]? = nil
    var grammarCheckedPlanKeys: [String]? = nil
    /// 当日整体计划是否全部完成：当天计划内的单词 / 语法模块都完成才为 true；真题不计入。
    var planCheckedIn: Bool? = nil

    /// 任意学习 / 测试活动（不代表当天已打卡）。
    var hasActivity: Bool {
        learned > 0 || reviewed > 0 || quizTotal > 0
            || (grammarLearned ?? 0) > 0 || (grammarReviewed ?? 0) > 0
    }
}

/// AI 释义缓存类型：单词 / 语法 / 真题题目。
enum AIExplanationKind: String {
    case word
    case grammar
    case examQuestion
    case sentence
}

/// AI 释义缓存条目：生成成功后保存，重新生成时覆盖 content 与 updatedAt（保留 createdAt）。
struct AIExplanation: Codable, Hashable {
    var content: String
    var provider: String?
    var model: String?
    var createdAt: Date
    var updatedAt: Date
}

/// 一次学习会话的时长（供学习时长与学习报告统计）。
struct StudySession: Codable, Hashable, Identifiable {
    var id: String
    var startedAt: Date
    var endedAt: Date
    var durationSeconds: Int
    /// word / grammar / exam / dictation
    var kind: String
}

/// 用户个人笔记（Markdown 文字 + 可选 Apple Pencil 手写墨迹），挂到单词 / 语法 / 题目。
struct UserNote: Codable, Hashable {
    var content: String
    var createdAt: Date
    var updatedAt: Date
    /// 手写墨迹（PencilKit `PKDrawing.dataRepresentation()`）；nil 表示没有手写内容，兼容旧笔记。
    var inkData: Data? = nil

    var hasInk: Bool { !(inkData ?? Data()).isEmpty }
}

/// 句子结构解析记录：每句保留最近一次解析原文、参考译文与结果，供「历史记录」回看。
struct SentenceAnalysisRecord: Codable, Hashable, Identifiable {
    /// 与解析键一致：去掉首尾空白的原句。
    var sentence: String
    var reference: String
    var result: String
    var createdAt: Date
    var updatedAt: Date

    var id: String { sentence }
}

/// 测试结果按「单词/语法 × 级别」累计的正确 / 总题数，用于强弱项分析。
struct QuizBucket: Codable, Hashable {
    var correct: Int = 0
    var total: Int = 0

    var accuracy: Double { total > 0 ? Double(correct) / Double(total) : 0 }
}

struct PersistedState: Codable, Equatable {
    var settings: AppSettings = AppSettings()
    var wordStates: [String: WordState] = [:]
    var plans: [String: PlanProgress] = [:]
    var lastLevelRaw: String?
    var studyLog: [String: StudyDayRecord] = [:]
    /// 语法掌握 / 语法本状态，键为 grammar.json 或 grammar_ext.json 的条目 id。
    var grammarStates: [String: GrammarState]? = nil
    /// 语法学习计划库，键为 `N5…N1` 或 `collection:<合集ID>`；切换计划不会删除其他计划。
    var grammarPlans: [String: GrammarPlanProgress]? = nil
    /// 当前激活的语法计划键。
    var grammarLastKeyRaw: String? = nil
    /// AI 释义缓存，键为 `word:<id>` / `grammar:<id>` / `examQuestion:<examID>:<questionID>`。
    var aiExplanations: [String: AIExplanation]? = nil
    /// 错题本：真题错题、平时练习错题与手动添加的题目。
    var wrongBook: [WrongBookEntry]? = nil
    /// 考试记录：每次交卷或时间到的成绩与各板块统计。
    var examRecords: [ExamRecord]? = nil
    /// 学习会话时长记录（按天累计秒数）。
    var studySessions: [StudySession]? = nil
    /// 个人笔记，键为 `word:<id>` / `grammar:<id>` / `exam:<examID>:<questionID>`。
    var notes: [String: UserNote]? = nil
    /// 测试结果强弱项分析，键为 `word:<级别>` / `grammar:<级别>`。
    var quizBuckets: [String: QuizBucket]? = nil
    /// 句子结构解析历史记录，键为去掉首尾空白的原句。
    var sentenceAnalyses: [String: SentenceAnalysisRecord]? = nil
}

/// 备份文件内容：主状态、独立保存在 SQLite `exam_answers` 表的真题练习作答，以及暂停中的考试会话。
struct BackupArchive: Codable {
    var state: PersistedState
    var examAnswers: [String: [String: Int]] = [:]
    /// 可空以兼容旧备份；旧备份没有考试会话。
    var examSessions: [String: ExamSessionSnapshot]? = nil
}

// MARK: - Learning tasks

enum TaskKind: String, Codable {
    case learn
    case review

    var title: String { self == .learn ? "记忆" : "复习" }
}

struct StudyTask: Identifiable, Hashable {
    var id: String
    var kind: TaskKind
    var listIndex: Int
    var done: Bool

    var listNumber: Int { listIndex + 1 }

    var displayName: String { "词单\(listNumber)" }

    var actionTitle: String { "完成词单\(listNumber)的\(kind.title)打卡" }
}

/// 今日学习计划中的单个模块（单词或语法）：当天要新学与复习的任务及完成情况。
struct TodayPlanModule: Equatable {
    let totalTasks: Int
    let doneTasks: Int
    let newItems: Int
    let reviewItems: Int
    let unit: String

    var isDone: Bool { totalTasks > 0 && doneTasks >= totalTasks }
    var progress: Double { totalTasks > 0 ? Double(doneTasks) / Double(totalTasks) : 0 }

    /// 例：「新学 20 词 · 复习 40 词」；没有对应项时省略。
    var itemsText: String {
        var parts: [String] = []
        if newItems > 0 { parts.append("新学 \(newItems) \(unit)") }
        if reviewItems > 0 { parts.append("复习 \(reviewItems) \(unit)") }
        return parts.joined(separator: " · ")
    }
}

/// 今日学习计划汇总：当日需新学 / 复习的单词与语法任务。
struct TodayPlanSummary: Equatable {
    let word: TodayPlanModule?
    let grammar: TodayPlanModule?
    /// 今天是否已经完成过打卡（切换计划后会保留）。
    var todayCheckedIn: Bool = false
    /// 例如「单词新计划明天开始」；nil 表示没有延后计划。
    var deferredNotice: String? = nil

    var hasTasks: Bool { word != nil || grammar != nil }

    var allDone: Bool {
        let modules = [word, grammar].compactMap { $0 }
        if modules.isEmpty { return todayCheckedIn }
        return modules.allSatisfy { $0.isDone }
    }

    var completedTasks: Int {
        [word, grammar].compactMap { $0 }.reduce(0) { $0 + $1.doneTasks }
    }

    var totalTasks: Int {
        [word, grammar].compactMap { $0 }.reduce(0) { $0 + $1.totalTasks }
    }

    /// 顶栏状态胶囊/窄屏条用的短文案。
    var shortText: String {
        guard hasTasks else { return "今日无学习任务" }
        if allDone { return "今日计划已完成" }
        return "今日计划 \(completedTasks) / \(totalTasks) 组"
    }
}

// MARK: - Deterministic RNG for stable shuffles

struct SeededRNG: RandomNumberGenerator {
    var state: UInt64

    init(state: UInt64) { self.state = state == 0 ? 0x9E3779B97F4A7C15 : state }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
