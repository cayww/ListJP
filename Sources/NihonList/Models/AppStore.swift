import Foundation
import SwiftUI
import Combine

/// Single source of truth for settings, word states, plans and study progress.
/// A plan splits a word book into N word lists; day d learns list d and reviews
/// lists first learned 1/2/4/7/15 days earlier.
@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var state: PersistedState
    /// 启动后台加载（SQLite + 内置词库解码）完成后置为 true；此前界面只显示启动占位。
    @Published private(set) var isReady = false
    @Published var viewDay: Int = 1
    @Published var selectedTaskID: String?
    @Published var grammarViewDay: Int = 1
    @Published var grammarSelectedTaskID: String?
    @Published var toast: String?

    static let reviewOffsets = PlanConfig.defaultReviewOffsets
    /// 首次引导「跳过」标记；与 SetupView / RootView 的 @AppStorage 共用。
    static let setupSkippedKey = "setup.skipped"
    private static let deckPrefix = "deck:"
    private static let collectionPrefix = "collection:"

    private let database: SQLiteDatabase
    /// 所有落库 / 自动备份写入串行执行，避免主线程被整库重写阻塞，也避免备份并发写同一文件。
    private let saveQueue = DispatchQueue(label: "com.cay.nihonlist.persistence", qos: .utility)
    private var saveTask: Task<Void, Never>?
    private var examAnswersObserver: AnyCancellable?
    private var examSessionsObserver: AnyCancellable?
    private static let examAnswersBackupPendingKey = "autoBackup.examAnswersPending"
    private var examAnswersBackupPending: Bool {
        get { UserDefaults.standard.bool(forKey: Self.examAnswersBackupPendingKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.examAnswersBackupPendingKey) }
    }
    private static let examSessionsBackupPendingKey = "autoBackup.examSessionsPending"
    private var examSessionsBackupPending: Bool {
        get { UserDefaults.standard.bool(forKey: Self.examSessionsBackupPendingKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.examSessionsBackupPendingKey) }
    }
    /// 真题作答变更序号：异步备份完成后，只有序号未变才能清除待备份标记，避免吞掉备份期间的新变更。
    private var examAnswersRevision = 0
    private var examSessionsRevision = 0
    private var lastBadgeCount: Int?

    init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("NihonList", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let database = SQLiteDatabase(url: dir.appendingPathComponent("state.sqlite"))
        self.database = database
        self.state = PersistedState()
        // 提前启动练习作答与考试暂停会话的读取；观察器在首屏就绪前安装，避免把初始加载误当成变更。
        _ = ExamProgressStore.shared
        _ = ExamSessionStore.shared
        startInitialLoad(database: database)
    }

    /// 启动加载：SQLite 全量读取与内置词库/语法库 JSON 解码都放后台，完成后回主线程发布。
    private func startInitialLoad(database: SQLiteDatabase) {
        Task.detached(priority: .userInitiated) { [weak self] in
            let loaded = database.loadState()
            // 预热静态词库 / 语法库与搜索索引（首次访问要解码十几 MB JSON、做数万条文本归一化）。
            _ = VocabStore.shared
            _ = GrammarStore.shared
            _ = SearchView.allRows
            _ = GrammarLibraryView.allLibraryPoints
            _ = GrammarLibraryView.searchTextCache
            _ = GrammarLibraryView.fuzzyTextCache
            await self?.finishInitialLoad(loaded)
        }
    }

    private func finishInitialLoad(_ loaded: PersistedState?) async {
        await ExamProgressStore.shared.waitForInitialLoad()
        state = loaded ?? PersistedState()
        applyLibrarySettings()
        if let p = plan {
            viewDay = min(max(1, p.currentDay), maxDay(p))
        }
        if let g = grammarPlan {
            grammarViewDay = min(max(1, g.currentDay), grammarMaxDay(g))
        }
        observeExamAnswers()
        observeExamSessions()
        SyncService.shared.attach(
            provideState: { [weak self] in self?.state ?? PersistedState() },
            applyState: { [weak self] newState in self?.applySyncedState(newState) }
        )
        SyncService.shared.start()
        syncBadgeIfNeeded()
        isReady = true
    }

    /// 真题练习作答变化后也走统一保存链路：写入 SQLite、自动备份并触发同步。
    private func observeExamAnswers() {
        guard examAnswersObserver == nil else { return }
        examAnswersObserver = ExamProgressStore.shared.$answers
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.examAnswersBackupPending = true
                    self.examAnswersRevision += 1
                    self.scheduleSave()
                }
            }
    }

    /// 考试暂停会话变化后走统一保存链路，让自动备份及时包含最新的暂停进度。
    private func observeExamSessions() {
        guard examSessionsObserver == nil else { return }
        examSessionsObserver = ExamSessionStore.shared.$sessions
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.examSessionsBackupPending = true
                    self.examSessionsRevision += 1
                    self.scheduleSave()
                }
            }
    }

    // MARK: Persistence

    private func scheduleSave() {
        syncBadgeIfNeeded()
        saveTask?.cancel()
        let snapshot = state
        saveTask = Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await self?.enqueueSave(snapshot, notifySync: true)
        }
    }

    /// 将写入排进串行落库队列：SQLite 全量重写与自动备份都在后台队列执行，主线程只做入队。
    private func enqueueSave(_ snapshot: PersistedState, notifySync: Bool) {
        let database = self.database
        let autoBackupEnabled = snapshot.settings.autoBackupEnabled
        let examAnswers = ExamProgressStore.shared.answers
        let examSessions = ExamSessionStore.shared.sessions
        // 自动备份关闭时保留该标记，否则本次真题作答 / 考试会话变化会被普通保存静默吞掉，
        // 之后重新打开自动备份也不会立即刷新当日备份。
        let forceExamAnswers = examAnswersBackupPending
        let forceExamSessions = examSessionsBackupPending
        let forceBackup = forceExamAnswers || forceExamSessions
        let answersRevision = examAnswersRevision
        let sessionsRevision = examSessionsRevision
        saveQueue.async {
            database.saveState(snapshot)
            let archive = BackupArchive(state: snapshot, examAnswers: examAnswers, examSessions: examSessions)
            if let data = try? JSONEncoder().encode(archive) {
                AutoBackup.shared.backupIfNeeded(data: data, enabled: autoBackupEnabled, force: forceBackup)
                if forceBackup, autoBackupEnabled {
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        if forceExamAnswers, self.examAnswersRevision == answersRevision {
                            self.examAnswersBackupPending = false
                        }
                        if forceExamSessions, self.examSessionsRevision == sessionsRevision {
                            self.examSessionsBackupPending = false
                        }
                    }
                }
            }
            if notifySync {
                DispatchQueue.main.async {
                    SyncService.shared.scheduleSync()
                }
            }
        }
    }

    func saveNow(notifySync: Bool = true) {
        saveTask?.cancel()
        let snapshot = state
        enqueueSave(snapshot, notifySync: notifySync)
        syncBadgeIfNeeded()
    }

    /// 等待已排队的落库与备份全部完成（导出 / 恢复等需要确保落盘的异步场景）。
    func saveNowAndWait(notifySync: Bool = true) async {
        saveNow(notifySync: notifySync)
        await withCheckedContinuation { continuation in
            saveQueue.async { continuation.resume() }
        }
    }

    /// 应用同步合并后的状态：更新界面并仅写入本机，不触发再次同步。
    func applySyncedState(_ newState: PersistedState) {
        let merged = newState
        guard merged != state else { return }
        state = merged
        applyLibrarySettings()
        if let p = plan {
            viewDay = min(max(1, p.currentDay), maxDay(p))
        } else {
            viewDay = 1
        }
        selectedTaskID = nil
        if let g = grammarPlan {
            grammarViewDay = min(max(1, g.currentDay), grammarMaxDay(g))
        } else {
            grammarViewDay = 1
        }
        grammarSelectedTaskID = nil
        saveNow(notifySync: false)
    }

    // MARK: AI explanation cache

    private func aiCacheKey(_ kind: AIExplanationKind, id: String) -> String {
        "\(kind.rawValue):\(id)"
    }

    /// 读取已保存的 AI 释义；未生成过返回 nil。
    func cachedAIExplanation(kind: AIExplanationKind, id: String) -> String? {
        state.aiExplanations?[aiCacheKey(kind, id: id)]?.content
    }

    /// 保存 AI 释义：首次生成写入，重新生成覆盖内容（保留首次生成时间）。
    func saveAIExplanation(kind: AIExplanationKind, id: String, content: String) {
        let key = aiCacheKey(kind, id: id)
        var map = state.aiExplanations ?? [:]
        let now = Date()
        let provider = state.settings.aiProvider
        let model = state.settings.aiModel
        map[key] = AIExplanation(
            content: content,
            provider: provider.rawValue,
            model: model,
            createdAt: map[key]?.createdAt ?? now,
            updatedAt: now
        )
        state.aiExplanations = map
        saveNow()
    }

    // MARK: 句子结构解析记录

    /// 全部解析记录，按最近更新倒序。
    func sentenceAnalyses() -> [SentenceAnalysisRecord] {
        (state.sentenceAnalyses ?? [:]).values.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// 取某一句的历史解析记录（键为去掉首尾空白的原句）。
    func sentenceAnalysis(for sentence: String) -> SentenceAnalysisRecord? {
        state.sentenceAnalyses?[sentence.trimmingCharacters(in: .whitespacesAndNewlines)]
    }

    /// 保存 / 覆盖一句的解析记录；保留首次解析时间。
    func saveSentenceAnalysis(sentence: String, reference: String, result: String) {
        let key = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var map = state.sentenceAnalyses ?? [:]
        let now = Date()
        map[key] = SentenceAnalysisRecord(
            sentence: key,
            reference: reference.trimmingCharacters(in: .whitespacesAndNewlines),
            result: result,
            createdAt: map[key]?.createdAt ?? now,
            updatedAt: now
        )
        state.sentenceAnalyses = map
        saveNow()
    }

    /// 删除一条解析记录。
    func deleteSentenceAnalysis(sentence: String) {
        let key = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var map = state.sentenceAnalyses, map[key] != nil else { return }
        map.removeValue(forKey: key)
        state.sentenceAnalyses = map.isEmpty ? nil : map
        saveNow()
    }

    /// 清空全部句子结构解析记录。
    func clearSentenceAnalyses() {
        guard state.sentenceAnalyses != nil else { return }
        state.sentenceAnalyses = nil
        saveNow()
    }

    // MARK: 错题本

    /// 全部错题 / 收藏条目，按加入时间倒序。
    func wrongBookEntries() -> [WrongBookEntry] {
        (state.wrongBook ?? []).sorted { $0.addedAt > $1.addedAt }
    }

    /// 是否作为错题收录（纯收藏条目不算错题）。
    func isInWrongBook(_ id: String) -> Bool {
        state.wrongBook?.contains { $0.id == id && $0.source != "收藏" } ?? false
    }

    func addWrongBook(_ entry: WrongBookEntry) {
        var list = state.wrongBook ?? []
        if let idx = list.firstIndex(where: { $0.id == entry.id }) {
            // 已是收藏条目：补上错题来源，同时保留收藏标记。
            list[idx].source = entry.source
            list[idx].selectedIndex = entry.selectedIndex
            list[idx].isFavorite = (list[idx].isFavorite ?? false) || (entry.isFavorite ?? false)
            // 旧条目没有听力音频上下文时顺手补齐，避免老收藏 / 老错题无法播放音频。
            if list[idx].audioMaterialID == nil {
                list[idx].audioMaterialID = entry.audioMaterialID
                list[idx].audioSubtitleHTML = entry.audioSubtitleHTML
            }
            state.wrongBook = list
            scheduleSave()
            return
        }
        list.insert(entry, at: 0)
        state.wrongBook = list
        scheduleSave()
    }

    func removeWrongBook(id: String) {
        guard var list = state.wrongBook, list.contains(where: { $0.id == id }) else { return }
        list.removeAll { $0.id == id }
        state.wrongBook = list
        scheduleSave()
    }

    func toggleWrongBook(_ entry: WrongBookEntry) {
        if isInWrongBook(entry.id) {
            removeWrongBookKeepingFavorite(id: entry.id)
        } else {
            addWrongBook(entry)
        }
    }

    func clearWrongBook() {
        guard state.wrongBook != nil else { return }
        state.wrongBook = nil
        scheduleSave()
    }

    /// 只清空错题本：保留纯收藏条目；同时被收藏的错题去掉错题身份后留在收藏本。
    func clearWrongBookOnly() {
        guard let list = state.wrongBook, !list.isEmpty else { return }
        var kept: [WrongBookEntry] = []
        for var entry in list {
            if entry.source == "收藏" {
                kept.append(entry)
            } else if entry.isFavorite ?? false {
                entry.source = "收藏"
                entry.selectedIndex = nil
                kept.append(entry)
            }
        }
        state.wrongBook = kept.isEmpty ? nil : kept
        scheduleSave()
    }

    /// 只清空收藏本：保留错题条目；纯收藏条目移除。
    func clearFavoritesOnly() {
        guard let list = state.wrongBook, !list.isEmpty else { return }
        var kept: [WrongBookEntry] = []
        for var entry in list {
            guard entry.isFavorite ?? false else {
                kept.append(entry)
                continue
            }
            entry.isFavorite = false
            if entry.source != "收藏" { kept.append(entry) }
        }
        state.wrongBook = kept.isEmpty ? nil : kept
        scheduleSave()
    }

    // MARK: 收藏题目（与错题本共用条目，isFavorite 标记；做对想回看的题也能单独收藏）

    func wrongBookEntries(kind: WrongBookKind) -> [WrongBookEntry] {
        let all = wrongBookEntries()
        switch kind {
        case .wrong: return all.filter { $0.source != "收藏" }
        case .favorite: return all.filter { $0.isFavorite ?? false }
        }
    }

    func isFavorite(_ id: String) -> Bool {
        state.wrongBook?.first { $0.id == id && ($0.isFavorite ?? false) } != nil
    }

    func favoriteCount() -> Int {
        (state.wrongBook ?? []).filter { $0.isFavorite ?? false }.count
    }

    /// 收藏 / 取消收藏。若该题已是错题，则只切换收藏标记，保留错题来源；
    /// 若从未收录，则新建一条 source="收藏" 的条目。
    func toggleFavorite(_ entry: WrongBookEntry) {
        var list = state.wrongBook ?? []
        if let idx = list.firstIndex(where: { $0.id == entry.id }) {
            let favorite = !(list[idx].isFavorite ?? false)
            list[idx].isFavorite = favorite
            if list[idx].audioMaterialID == nil {
                list[idx].audioMaterialID = entry.audioMaterialID
                list[idx].audioSubtitleHTML = entry.audioSubtitleHTML
            }
            if !favorite && list[idx].source == "收藏" {
                list.remove(at: idx)
            }
            state.wrongBook = list.isEmpty ? nil : list
            scheduleSave()
            return
        }
        var added = entry
        added.isFavorite = true
        added.source = "收藏"
        list.insert(added, at: 0)
        state.wrongBook = list
        scheduleSave()
    }

    /// 移出错题本时：纯收藏条目直接移除；错题且被收藏的只去掉错题身份、保留在收藏；否则移除条目。
    func removeWrongBookKeepingFavorite(id: String) {
        guard var list = state.wrongBook, let idx = list.firstIndex(where: { $0.id == id }) else { return }
        let entry = list[idx]
        if entry.source == "收藏" {
            list.remove(at: idx)
        } else if entry.isFavorite ?? false {
            list[idx].source = "收藏"
            list[idx].selectedIndex = nil
        } else {
            list.remove(at: idx)
        }
        state.wrongBook = list.isEmpty ? nil : list
        scheduleSave()
    }

    // MARK: 个人笔记

    func note(for key: String) -> String {
        state.notes?[key]?.content ?? ""
    }

    /// 已保存的手写墨迹；没有手写返回空 Data。
    func noteInk(for key: String) -> Data {
        state.notes?[key]?.inkData ?? Data()
    }

    /// 文字或手写任一非空都算有笔记。
    func hasNote(for key: String) -> Bool {
        guard let note = state.notes?[key] else { return false }
        return !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || note.hasInk
    }

    /// 保存笔记：文字与手写都为空时删除条目，否则整体覆盖并刷新更新时间。
    func setNote(_ content: String, inkData: Data? = nil, for key: String) {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let ink = (inkData?.isEmpty ?? true) ? nil : inkData
        var map = state.notes ?? [:]
        if trimmed.isEmpty && ink == nil {
            map.removeValue(forKey: key)
            guard state.notes != nil else { return }
        } else {
            let now = Date()
            map[key] = UserNote(
                content: content,
                createdAt: map[key]?.createdAt ?? now,
                updatedAt: now,
                inkData: ink
            )
        }
        state.notes = map.isEmpty ? nil : map
        scheduleSave()
    }

    func allNotes() -> [(key: String, note: UserNote)] {
        (state.notes ?? [:]).map { ($0.key, $0.value) }
            .sorted { $0.note.updatedAt > $1.note.updatedAt }
    }

    /// 清空笔记本（全部文字与手写笔记）。
    func clearAllNotes() {
        guard state.notes != nil else { return }
        state.notes = nil
        scheduleSave()
    }

    // MARK: 学习会话时长

    private var studySessionStart: Date? = nil

    func beginStudySession() {
        guard studySessionStart == nil else { return }
        studySessionStart = Date()
    }

    /// 结束当前前台会话，时长 >= 15 秒才计入，避免短暂切屏误记。
    func endStudySession() {
        guard let start = studySessionStart else { return }
        studySessionStart = nil
        let end = Date()
        let seconds = Int(end.timeIntervalSince(start))
        guard seconds >= 15 else { return }
        var list = state.studySessions ?? []
        list.append(StudySession(
            id: UUID().uuidString,
            startedAt: start,
            endedAt: end,
            durationSeconds: seconds,
            kind: "study"
        ))
        // 只保留最近 1000 段会话
        if list.count > 1000 { list = Array(list.suffix(1000)) }
        state.studySessions = list
        // 退到后台/切走时立即落盘，避免延迟写入被系统挂起
        saveNow(notifySync: false)
    }

    /// 指定日期（dayKey）的学习时长（秒）。
    func studySeconds(dayKey: String) -> Int {
        (state.studySessions ?? []).reduce(0) { total, s in
            total + (Self.dayKey(s.startedAt) == dayKey ? s.durationSeconds : 0)
        }
    }

    /// 最近 N 天（含今天）的每日学习时长（秒），键为 dayKey。
    func studySecondsByDay(lastDays: Int) -> [String: Int] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .day, value: -(lastDays - 1), to: today) ?? today
        var out: [String: Int] = [:]
        for s in (state.studySessions ?? []) where s.startedAt >= start {
            let key = Self.dayKey(s.startedAt)
            out[key, default: 0] += s.durationSeconds
        }
        return out
    }

    func totalStudySeconds() -> Int {
        (state.studySessions ?? []).reduce(0) { $0 + $1.durationSeconds }
    }

    // MARK: 考试记录

    func examRecords() -> [ExamRecord] {
        (state.examRecords ?? []).sorted { $0.finishedAt > $1.finishedAt }
    }

    func addExamRecord(_ record: ExamRecord) {
        var list = state.examRecords ?? []
        list.insert(record, at: 0)
        // 只保留最近 200 条，避免状态文件无限增长
        if list.count > 200 { list = Array(list.prefix(200)) }
        state.examRecords = list
        scheduleSave()
    }

    func clearExamRecords() {
        guard state.examRecords != nil else { return }
        state.examRecords = nil
        scheduleSave()
    }

    // MARK: Backup (export / import)

    /// 导出全部学习数据（包括 SQLite 中的练习作答与考试会话）为 JSON。
    func exportBackup() -> Data? {
        saveNow()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let archive = BackupArchive(
            state: state,
            examAnswers: ExamProgressStore.shared.answers,
            examSessions: ExamSessionStore.shared.sessions
        )
        return try? encoder.encode(archive)
    }

    /// 从备份 JSON 恢复全部数据。成功返回 true；文件格式不对返回 false 且不改动现有数据。
    func importBackup(from data: Data) -> Bool {
        // 兼容旧版本直接导出的 PersistedState JSON，避免升级后旧备份无法恢复。
        let decoded: BackupArchive
        if let archive = try? JSONDecoder().decode(BackupArchive.self, from: data) {
            decoded = archive
        } else if let legacyState = try? JSONDecoder().decode(PersistedState.self, from: data) {
            decoded = BackupArchive(state: legacyState)
        } else {
            return false
        }
        state = decoded.state
        ExamProgressStore.shared.replaceAll(decoded.examAnswers)
        ExamSessionStore.shared.replaceAll(decoded.examSessions ?? [:])
        applyLibrarySettings()
        if let p = plan {
            viewDay = min(max(1, p.currentDay), maxDay(p))
        } else {
            viewDay = 1
        }
        selectedTaskID = nil
        if let g = grammarPlan {
            grammarViewDay = min(max(1, g.currentDay), grammarMaxDay(g))
        } else {
            grammarViewDay = 1
        }
        grammarSelectedTaskID = nil
        saveNow()
        return true
    }

    // MARK: Library context

    static let extendedPrefix = "ext:"

    var vocabLibrary: VocabLibrary { state.settings.vocabLibrary }
    var grammarLibrary: GrammarLibrary { state.settings.grammarLibrary }

    /// 计划键所属的内置库（扩展库计划键统一带 `ext:` 前缀）。
    static func library(forPlanKey key: String) -> VocabLibrary {
        key.hasPrefix(extendedPrefix) ? .extended : .standard
    }

    static func grammarLibrary(forPlanKey key: String) -> GrammarLibrary {
        key.hasPrefix(extendedPrefix) ? .extended : .standard
    }

    static func levelPlanKey(level: JLPTLevel, library: VocabLibrary) -> String {
        let suffix = level == .unleveled ? "未分级" : level.rawValue
        return library.planKeyPrefix + suffix
    }

    static func parseLevelPlanKey(_ key: String) -> (library: VocabLibrary, level: JLPTLevel)? {
        if key.hasPrefix(extendedPrefix) {
            let rest = String(key.dropFirst(extendedPrefix.count))
            let raw = rest == "未分级" ? "" : rest
            guard let lv = JLPTLevel(rawValue: raw) else { return nil }
            return (.extended, lv)
        }
        guard let lv = JLPTLevel(rawValue: key) else { return nil }
        return (.standard, lv)
    }

    static func collectionPlanKey(collectionID: String) -> String {
        collectionPrefix + collectionID
    }

    static func collectionPlanKey(collectionID: String, library: VocabLibrary) -> String {
        library.planKeyPrefix + collectionPrefix + collectionID
    }

    static func grammarCollectionPlanKey(collectionID: String, library: GrammarLibrary) -> String {
        library.planKeyPrefix + collectionPrefix + collectionID
    }

    func grammarLevelKey(_ level: String) -> String {
        grammarLibrary.planKeyPrefix + level
    }

    func grammarCollectionKey(_ collectionID: String) -> String {
        Self.grammarCollectionPlanKey(collectionID: collectionID, library: grammarLibrary)
    }

    /// 依据设置同步两个内置库的当前版本，并清理与当前词库/语法库不匹配的当前计划指针。
    private func applySelectedVocabLibrary(_ library: VocabLibrary) {
        state.settings.vocabLibraryRaw = library == .standard ? nil : library.rawValue
        VocabStore.shared.selectLibrary(library)
    }

    private func applySelectedGrammarLibrary(_ library: GrammarLibrary) {
        state.settings.grammarLibraryRaw = library == .standard ? nil : library.rawValue
        GrammarStore.shared.selectLibrary(library)
    }

    /// Align active library with current plan; drop removed custom-deck plans.
    private func applyLibrarySettings() {
        state.plans = state.plans.filter { !$0.key.hasPrefix(Self.deckPrefix) }
        if let raw = state.lastLevelRaw, state.plans[raw] == nil {
            state.lastLevelRaw = nil
        }
        if let raw = state.grammarLastKeyRaw, (state.grammarPlans ?? [:])[raw] == nil {
            state.grammarLastKeyRaw = nil
        }
        if let raw = state.lastLevelRaw {
            applySelectedVocabLibrary(Self.library(forPlanKey: raw))
        } else {
            VocabStore.shared.selectLibrary(vocabLibrary)
        }
        if let raw = state.grammarLastKeyRaw {
            applySelectedGrammarLibrary(Self.grammarLibrary(forPlanKey: raw))
        } else {
            GrammarStore.shared.selectLibrary(grammarLibrary)
        }
    }


    // MARK: Plan access

    var activeLevel: JLPTLevel? {
        guard let key = activePlanKey, let parsed = Self.parseLevelPlanKey(key) else { return nil }
        return parsed.level
    }

    var activeCollectionID: String? {
        guard let key = activePlanKey else { return nil }
        let library = Self.library(forPlanKey: key)
        let prefix = library.planKeyPrefix + Self.collectionPrefix
        guard key.hasPrefix(prefix) else { return nil }
        let id = String(key.dropFirst(prefix.count))
        return VocabStore.shared.collection(id: id, library: library) != nil ? id : nil
    }

    var activeCollection: VocabCollection? {
        guard let id = activeCollectionID, let key = activePlanKey else { return nil }
        return VocabStore.shared.collection(id: id, library: Self.library(forPlanKey: key))
    }

    var activeTitle: String {
        if let collection = activeCollection { return collection.name }
        return activeLevel?.title ?? "—"
    }

    /// 当前计划来源说明，如「标准词库 · 精选合集」「扩展词库 · 词书」「扩展词库 · JLPT 分级」。
    var activeSourceNote: String {
        guard let p = plan else { return "" }
        return sourceNote(for: p.config)
    }

    func sourceNote(for config: PlanConfig) -> String {
        let library = config.library
        if let collectionID = config.collectionID,
           let collection = VocabStore.shared.collection(id: collectionID, library: library) {
            let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
            return "\(library.title) · \(kind)"
        }
        return "\(library.title) · JLPT 分级"
    }

    var activePlanKey: String? {
        guard let raw = state.lastLevelRaw, state.plans[raw] != nil else { return nil }
        return raw
    }

    var plan: PlanProgress? {
        guard let key = activePlanKey else { return nil }
        return state.plans[key]
    }

    func plan(for level: JLPTLevel, library: VocabLibrary? = nil) -> PlanProgress? {
        let lib = library ?? vocabLibrary
        return state.plans[Self.levelPlanKey(level: level, library: lib)]
    }

    func plan(forCollection collectionID: String, library: VocabLibrary? = nil) -> PlanProgress? {
        let lib = library ?? vocabLibrary
        return state.plans[Self.collectionPlanKey(collectionID: collectionID, library: lib)]
    }

    func planKey(for config: PlanConfig) -> String {
        let library = config.library
        if let collectionID = config.collectionID {
            return Self.collectionPlanKey(collectionID: collectionID, library: library)
        }
        return Self.levelPlanKey(level: config.level, library: library)
    }

    func planTitle(for config: PlanConfig) -> String {
        if let collectionID = config.collectionID,
           let collection = VocabStore.shared.collection(id: collectionID, library: config.library) {
            return collection.name
        }
        return config.level.title
    }

    /// 计划库中的单词计划条目：跨标准 / 扩展两套词库与全部词书合集。切换不会删除其他计划。
    struct WordPlanEntry: Identifiable {
        let key: String
        let title: String
        let subtitle: String
        let plan: PlanProgress
        let order: Int
        var id: String { key }
        var wordCount: Int { plan.lists.reduce(0) { $0 + $1.count } }
    }

    func wordPlanEntries() -> [WordPlanEntry] {
        var entries: [WordPlanEntry] = []
        for (libIndex, library) in VocabLibrary.allCases.enumerated() {
            let base = libIndex * 1000
            for (idx, level) in library.levels.enumerated() {
                let key = Self.levelPlanKey(level: level, library: library)
                if let p = state.plans[key] {
                    let subtitle = level == .unleveled
                        ? "\(library.title) · 其他词汇"
                        : "\(library.title) · JLPT 分级"
                    entries.append(WordPlanEntry(key: key, title: level.title, subtitle: subtitle, plan: p, order: base + idx))
                }
            }
            for (idx, collection) in VocabStore.shared.collections(for: library).enumerated() {
                let key = Self.collectionPlanKey(collectionID: collection.id, library: library)
                if let p = state.plans[key] {
                    let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
                    let subtitle = "\(library.title) · \(kind)"
                    entries.append(WordPlanEntry(key: key, title: collection.name, subtitle: subtitle, plan: p, order: base + 100 + idx))
                }
            }
        }
        return entries.sorted { $0.order < $1.order }
    }

    /// 计划是否被延后到未来某天开始（如「明天开始」）。
    func isPlanDeferred(startDate: String?) -> Bool {
        guard let startDate, !startDate.isEmpty else { return false }
        return startDate > Self.dayKey()
    }

    /// 今天该模块是否已经完成打卡。
    func hasCheckedInToday(for subject: PlanSubject) -> Bool {
        let rec = state.studyLog[Self.dayKey()]
        switch subject {
        case .words: return rec?.wordCheckedIn == true
        case .grammar: return rec?.grammarCheckedIn == true
        }
    }

    /// 指定计划今天是否已经完成过打卡（同一天先后打卡多个计划时按计划键区分）。
    func isPlanCompletedToday(subject: PlanSubject, key: String) -> Bool {
        let rec = state.studyLog[Self.dayKey()]
        switch subject {
        case .words:
            guard rec?.wordCheckedIn == true else { return false }
            if let keys = rec?.wordCheckedPlanKeys { return keys.contains(key) }
            return activePlanKey == key
        case .grammar:
            guard rec?.grammarCheckedIn == true else { return false }
            if let keys = rec?.grammarCheckedPlanKeys { return keys.contains(key) }
            return grammarActiveKey == key
        }
    }

    /// 切换单词计划（保留所有计划的原有数据），并同步浏览词库为该计划所属库。目标计划不存在时返回 false。
    /// - Parameter deferToTomorrow: 今天已打卡后切换计划时，选择把目标计划延后到明天开始。
    @discardableResult
    func switchWordPlan(key: String, deferToTomorrow: Bool = false) -> Bool {
        guard var p = state.plans[key] else { return false }
        if deferToTomorrow {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            p.startDate = Self.dayKey(tomorrow)
        } else if let start = p.startDate, start > Self.dayKey() {
            // 用户选择「今天先学新计划」或直接切回计划时，取消之前设置的延后开始。
            p.startDate = nil
        }
        state.plans[key] = p
        state.lastLevelRaw = key
        applySelectedVocabLibrary(Self.library(forPlanKey: key))
        viewDay = deferToTomorrow ? 1 : min(max(1, p.currentDay), maxDay(p))
        selectedTaskID = nil
        saveNow()
        return true
    }

    private func markWordPlanCheckedInToday(_ key: String?) {
        guard let key else { return }
        let day = Self.dayKey()
        var rec = state.studyLog[day] ?? StudyDayRecord()
        var keys = rec.wordCheckedPlanKeys ?? []
        if !keys.contains(key) { keys.append(key) }
        rec.wordCheckedPlanKeys = keys
        state.studyLog[day] = rec
    }

    private func markGrammarPlanCheckedInToday(_ key: String?) {
        guard let key else { return }
        let day = Self.dayKey()
        var rec = state.studyLog[day] ?? StudyDayRecord()
        var keys = rec.grammarCheckedPlanKeys ?? []
        if !keys.contains(key) { keys.append(key) }
        rec.grammarCheckedPlanKeys = keys
        state.studyLog[day] = rec
    }

    /// 删除计划库中的指定单词计划；删除当前计划时自动切到最近创建的其他计划（可跨库）。
    func deleteWordPlan(key: String) {
        guard state.plans[key] != nil else { return }
        state.plans.removeValue(forKey: key)
        if state.lastLevelRaw == key {
            if let next = state.plans.max(by: { $0.value.config.createdAt < $1.value.config.createdAt }) {
                state.lastLevelRaw = next.key
                applySelectedVocabLibrary(Self.library(forPlanKey: next.key))
                viewDay = min(max(1, next.value.currentDay), maxDay(next.value))
            } else {
                state.lastLevelRaw = nil
                viewDay = 1
            }
            selectedTaskID = nil
        }
        saveNow()
    }

    func maxDay(_ p: PlanProgress) -> Int {
        p.lists.count + (p.config.effectiveReviewOffsets.max() ?? 15)
    }

    var settings: AppSettings {
        get { state.settings }
        set { state.settings = newValue; scheduleSave() }
    }

    func updateSettings(_ body: (inout AppSettings) -> Void) {
        var s = state.settings
        body(&s)
        state.settings = s
        scheduleSave()
    }

    // MARK: Word lookup / states

    func word(_ id: String) -> VocabWord? {
        VocabStore.shared.wordInAnyLibrary(id)
    }

    func hardness(_ id: String) -> Int { state.wordStates[id]?.hardness ?? 0 }

    func meaning(for word: VocabWord) -> String {
        if let override = state.wordStates[word.id]?.meaningOverride, !override.isEmpty { return override }
        return word.m
    }

    func isStarred(_ id: String) -> Bool { state.wordStates[id]?.starredAt != nil }

    private func updateWordState(_ id: String, _ body: (inout WordState) -> Void) {
        var s = state.wordStates[id] ?? WordState()
        body(&s)
        state.wordStates[id] = s
        scheduleSave()
    }

    func addHardness(_ id: String) { updateWordState(id) { $0.hardness += 1 } }

    func decreaseHardness(_ id: String) { updateWordState(id) { $0.hardness = max(0, $0.hardness - 1) } }

    func star(_ word: VocabWord) {
        guard state.wordStates[word.id]?.starredAt == nil else { return }
        updateWordState(word.id) { $0.starredAt = Date() }
    }

    func unstar(_ word: VocabWord) {
        updateWordState(word.id) { s in
            s.starredAt = nil
            s.meaningOverride = nil
        }
    }

    func setMeaning(for word: VocabWord, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = VocabStore.shared.word(word.id)?.m ?? word.m
        updateWordState(word.id) { s in
            s.meaningOverride = (trimmed.isEmpty || trimmed == base) ? nil : trimmed
        }
    }

    /// 生词本：全部已收藏单词，按加入时间倒序。
    func starredWords() -> [VocabWord] {
        var items: [(VocabWord, Date)] = []
        for (id, s) in state.wordStates {
            guard s.starredAt != nil else { continue }
            if let w = word(id) { items.append((w, s.starredAt ?? Date.distantPast)) }
        }
        items.sort { $0.1 > $1.1 }
        return items.map { $0.0 }
    }

    // MARK: Creating plans

    @discardableResult
    func startPlan(level: JLPTLevel, totalLists: Int, sequential: Bool, reviewOffsets: [Int]? = nil, library: VocabLibrary? = nil) -> Bool {
        let lib = library ?? vocabLibrary
        return makePlan(
            words: VocabStore.shared.words(for: level, library: lib),
            level: level,
            collectionID: nil,
            totalLists: totalLists,
            sequential: sequential,
            reviewOffsets: reviewOffsets,
            library: lib
        )
    }

    /// 用词书 / 精选合集创建（或重开）单词计划；其他计划原样保留。
    @discardableResult
    func startCollectionPlan(collectionID: String, totalLists: Int = 15, sequential: Bool = false, reviewOffsets: [Int]? = nil, library: VocabLibrary? = nil) -> Bool {
        let lib = library ?? vocabLibrary
        guard let collection = VocabStore.shared.collection(id: collectionID, library: lib) else { return false }
        let words = VocabStore.shared.words(in: collection, library: lib)
        return makePlan(
            words: words,
            level: .n5,
            collectionID: collectionID,
            totalLists: totalLists,
            sequential: sequential,
            reviewOffsets: reviewOffsets,
            library: lib
        )
    }

    /// 从统一来源选项创建计划：自动切换到该来源所属词库，并进入对应学习模式。
    /// 当天已打卡后选择「明天开始」时，把新计划的 startDate 设为明天。
    @discardableResult
    func startPlan(
        from source: PlanSourceOption,
        totalLists: Int,
        sequential: Bool,
        reviewOffsets: [Int]?,
        deferToTomorrow: Bool = false
    ) -> Bool {
        let ok: Bool
        switch source.subject {
        case .words:
            state.settings.studyModeRaw = StudyMode.words.rawValue
            let lib = VocabLibrary(rawValue: source.libraryRaw) ?? .standard
            switch source.kind {
            case .level(let raw):
                guard let level = JLPTLevel(rawValue: raw) else { return false }
                ok = startPlan(level: level, totalLists: totalLists, sequential: sequential, reviewOffsets: reviewOffsets, library: lib)
            case .collection(let id):
                ok = startCollectionPlan(collectionID: id, totalLists: totalLists, sequential: sequential, reviewOffsets: reviewOffsets, library: lib)
            }
        case .grammar:
            state.settings.studyModeRaw = StudyMode.grammar.rawValue
            let lib = GrammarLibrary(rawValue: source.libraryRaw) ?? .standard
            switch source.kind {
            case .level(let level):
                ok = startGrammarPlan(level: level, totalLists: totalLists, sequential: sequential, reviewOffsets: reviewOffsets, library: lib)
            case .collection(let id):
                ok = startGrammarCollectionPlan(collectionID: id, totalLists: totalLists, sequential: sequential, reviewOffsets: reviewOffsets, library: lib)
            }
        }
        guard ok, deferToTomorrow else { return ok }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let startDate = Self.dayKey(tomorrow)
        switch source.subject {
        case .words:
            if let key = activePlanKey, var p = state.plans[key] {
                p.startDate = startDate
                state.plans[key] = p
            }
        case .grammar:
            if let key = grammarActiveKey, var dict = state.grammarPlans, var p = dict[key] {
                p.startDate = startDate
                dict[key] = p
                state.grammarPlans = dict
            }
        }
        saveNow()
        return ok
    }

    private func makePlan(
        words all: [VocabWord],
        level: JLPTLevel,
        collectionID: String? = nil,
        totalLists: Int,
        sequential: Bool,
        reviewOffsets: [Int]?,
        library: VocabLibrary
    ) -> Bool {
        guard !all.isEmpty else { return false }
        let now = Date()
        let seed = UInt64(now.timeIntervalSince1970 * 1000) ^ UInt64.random(in: 0...UInt64.max)
        let ordered: [VocabWord]
        if sequential {
            ordered = all.sorted { $0.k.localizedStandardCompare($1.k) == .orderedAscending }
        } else {
            var rng = SeededRNG(state: seed)
            ordered = all.shuffled(using: &rng)
        }
        let n = max(1, min(totalLists, ordered.count))
        let per = Int(ceil(Double(ordered.count) / Double(n)))
        var lists: [[String]] = []
        var i = 0
        while i < ordered.count {
            let j = min(i + per, ordered.count)
            lists.append(ordered[i..<j].map { $0.id })
            i = j
        }
        var config = PlanConfig(level: level, totalLists: n, sequential: sequential, seed: seed, createdAt: now)
        config.collectionID = collectionID
        config.libraryRaw = library == .extended ? VocabLibrary.extended.rawValue : nil
        if let reviewOffsets, !reviewOffsets.isEmpty {
            config.customReviewOffsets = reviewOffsets
        }
        let p = PlanProgress(
            config: config,
            lists: lists,
            dayDone: [:],
            known: [:],
            currentDay: 1,
            sortMode: .initial,
            shuffleSeed: seed &+ 0x517CC1B727220A95
        )
        let key = planKey(for: config)
        state.plans[key] = p
        state.lastLevelRaw = key
        applySelectedVocabLibrary(library)
        viewDay = 1
        selectedTaskID = nil
        saveNow()
        return true
    }

    func switchLevel(_ level: JLPTLevel) {
        let key = Self.levelPlanKey(level: level, library: vocabLibrary)
        if state.plans[key] != nil {
            _ = switchWordPlan(key: key)
        }
    }

    func switchCollection(_ collectionID: String) {
        guard VocabStore.shared.collection(id: collectionID) != nil else { return }
        let key = Self.collectionPlanKey(collectionID: collectionID, library: vocabLibrary)
        if state.plans[key] != nil {
            _ = switchWordPlan(key: key)
        }
    }

    func restartCurrentPlan() {
        guard let p = plan else { return }
        let lib = p.config.library
        if let collectionID = p.config.collectionID {
            startCollectionPlan(
                collectionID: collectionID,
                totalLists: p.config.totalLists,
                sequential: p.config.sequential,
                reviewOffsets: p.config.customReviewOffsets,
                library: lib
            )
        } else {
            startPlan(
                level: p.config.level,
                totalLists: p.config.totalLists,
                sequential: p.config.sequential,
                reviewOffsets: p.config.customReviewOffsets,
                library: lib
            )
        }
    }

    /// 清除当前单词计划；若计划库中还有其他计划（可跨库）则自动切换过去。
    func clearCurrentPlan() {
        guard let p = plan else { return }
        let key = planKey(for: p.config)
        state.plans.removeValue(forKey: key)
        if let next = state.plans.max(by: { $0.value.config.createdAt < $1.value.config.createdAt }) {
            state.lastLevelRaw = next.key
            applySelectedVocabLibrary(Self.library(forPlanKey: next.key))
            viewDay = min(max(1, next.value.currentDay), maxDay(next.value))
        } else {
            state.lastLevelRaw = nil
            viewDay = 1
        }
        selectedTaskID = nil
        saveNow()
    }

    /// 清除单词掌握记录（各计划中标记为已掌握的词单列表），保留生词本、不熟程度与计划进度。
    func clearMasteredWords() {
        var changed = false
        for key in state.plans.keys {
            guard var p = state.plans[key], !p.known.isEmpty else { continue }
            p.known = [:]
            state.plans[key] = p
            changed = true
        }
        if changed { scheduleSave() }
    }

    /// 清空生词本：取消全部星标并恢复被改写释义；保留已掌握记录与不熟程度。
    func clearWordbook() {
        var states = state.wordStates
        for (id, var s) in states {
            guard s.starredAt != nil || s.meaningOverride != nil else { continue }
            s.starredAt = nil
            s.meaningOverride = nil
            states[id] = s
        }
        state.wordStates = states
        scheduleSave()
    }

    func clearWordRecords() {
        state.wordStates = [:]
        for key in state.plans.keys {
            guard var p = state.plans[key] else { continue }
            p.known = [:]
            state.plans[key] = p
        }
        scheduleSave()
    }

    func resetAllData() {
        state = PersistedState()
        viewDay = 1
        selectedTaskID = nil
        grammarViewDay = 1
        grammarSelectedTaskID = nil
        ExamProgressStore.shared.resetAll()
        ExamSessionStore.shared.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.setupSkippedKey)
        saveNow()
    }

    // MARK: Plan schedule (Day1 + reviews at +1, +2, +4, +7, +15)

    func tasks(forDay day: Int) -> [StudyTask] {
        guard let p = plan, day >= 1 else { return [] }
        let done = Set(p.dayDone[String(day)] ?? [])
        var result: [StudyTask] = []
        if day <= p.lists.count, !p.lists[day - 1].isEmpty {
            result.append(StudyTask(id: "n", kind: .learn, listIndex: day - 1, done: done.contains("n")))
        }
        for offset in p.config.effectiveReviewOffsets {
            let listNumber = day - offset
            guard listNumber >= 1, listNumber <= p.lists.count, !p.lists[listNumber - 1].isEmpty else { continue }
            let key = "r-\(listNumber)"
            result.append(StudyTask(id: key, kind: .review, listIndex: listNumber - 1, done: done.contains(key)))
        }
        return result
    }

    var tasksForViewDay: [StudyTask] { tasks(forDay: viewDay) }

    var currentTask: StudyTask? {
        let list = tasksForViewDay
        if let id = selectedTaskID, let t = list.first(where: { $0.id == id }) { return t }
        return list.first
    }

    /// 今日学习计划：按计划进度整理当日要新学 / 复习的单词与语法任务。
    /// 当天任务全部完成后计划会自动进入下一天，此时用今日打卡记录回看刚完成的那一天。
    func todayPlanSummary() -> TodayPlanSummary {
        let rec = record(key: Self.dayKey())
        let wordDeferred = isPlanDeferred(startDate: plan?.startDate)
        let grammarDeferred = isPlanDeferred(startDate: grammarPlan?.startDate)
        var word: TodayPlanModule?
        if let p = plan, !wordDeferred {
            let activeKey = activePlanKey
            let checkedForPlan: Bool = {
                guard rec?.wordCheckedIn == true else { return false }
                if let keys = rec?.wordCheckedPlanKeys { return activeKey.map(keys.contains) ?? false }
                return true
            }()
            word = todayPlanModule(
                checkedToday: checkedForPlan,
                currentDay: p.currentDay,
                tasks: { day in
                    tasks(forDay: day).map { (listIndex: $0.listIndex, kind: $0.kind, done: $0.done) }
                },
                itemCount: { idx in
                    (idx >= 0 && idx < p.lists.count) ? p.lists[idx].count : 0
                },
                unit: "词"
            )
        }
        var grammar: TodayPlanModule?
        if let p = grammarPlan, !grammarDeferred {
            let activeKey = grammarActiveKey
            let checkedForPlan: Bool = {
                guard rec?.grammarCheckedIn == true else { return false }
                if let keys = rec?.grammarCheckedPlanKeys { return activeKey.map(keys.contains) ?? false }
                return true
            }()
            grammar = todayPlanModule(
                checkedToday: checkedForPlan,
                currentDay: p.currentDay,
                tasks: { day in
                    grammarTasks(forDay: day).map { (listIndex: $0.listIndex, kind: $0.kind, done: $0.done) }
                },
                itemCount: { idx in
                    (idx >= 0 && idx < p.lists.count) ? p.lists[idx].count : 0
                },
                unit: "条"
            )
        }
        let notice: String?
        switch (wordDeferred, grammarDeferred) {
        case (true, true): notice = "新计划明天开始"
        case (true, false): notice = "单词新计划明天开始"
        case (false, true): notice = "语法新计划明天开始"
        case (false, false): notice = nil
        }
        let checkedInToday = rec.map { isPlanCheckedIn(record: $0) } ?? false
        return TodayPlanSummary(
            word: word,
            grammar: grammar,
            todayCheckedIn: checkedInToday,
            deferredNotice: notice
        )
    }

    private func todayPlanModule(
        checkedToday: Bool,
        currentDay: Int,
        tasks: (Int) -> [(listIndex: Int, kind: TaskKind, done: Bool)],
        itemCount: (Int) -> Int,
        unit: String
    ) -> TodayPlanModule? {
        var day = currentDay
        if checkedToday {
            // 找到今天刚完成的计划天（当天任务完成时 currentDay 已前进到下一天）。
            for candidate in stride(from: currentDay, through: 1, by: -1) {
                let list = tasks(candidate)
                if !list.isEmpty && list.allSatisfy({ $0.done }) {
                    day = candidate
                    break
                }
            }
        }
        let list = tasks(day)
        guard !list.isEmpty else { return nil }
        var newItems = 0
        var reviewItems = 0
        for t in list {
            let c = itemCount(t.listIndex)
            if t.kind == .learn { newItems += c } else { reviewItems += c }
        }
        return TodayPlanModule(
            totalTasks: list.count,
            doneTasks: list.filter { $0.done }.count,
            newItems: newItems,
            reviewItems: reviewItems,
            unit: unit
        )
    }

    func select(_ task: StudyTask) {
        selectedTaskID = task.id
    }

    func dayComplete(_ day: Int) -> Bool {
        let list = tasks(forDay: day)
        return !list.isEmpty && list.allSatisfy { $0.done }
    }

    /// 完成某天后会自动进入下一天；此时尚未开始新一天任务，用于提示「下面是下一天的内容」。
    var isViewingNextWordDay: Bool {
        guard let p = plan, viewDay == p.currentDay, p.currentDay > 1 else { return false }
        guard dayComplete(p.currentDay - 1) else { return false }
        return (p.dayDone[String(p.currentDay)] ?? []).isEmpty
    }

    var canGoNextDay: Bool {
        guard let p = plan else { return false }
        // 回看已完成的历史天时，允许向后翻回 currentDay。
        if viewDay < p.currentDay { return true }
        return viewDay == p.currentDay && dayComplete(p.currentDay) && p.currentDay < maxDay(p)
    }

    func goNextDay() {
        guard let p = plan else { return }
        if viewDay < p.currentDay {
            viewDay += 1
            selectedTaskID = nil
            return
        }
        guard canGoNextDay else { return }
        var np = p
        np.currentDay += 1
        state.plans[planKey(for: p.config)] = np
        viewDay = np.currentDay
        selectedTaskID = nil
        scheduleSave()
    }

    func goPrevDay() {
        guard viewDay > 1 else { return }
        viewDay -= 1
        selectedTaskID = nil
    }

    /// Day labels in the plan table are tappable for completed / current days.
    func canJump(to day: Int) -> Bool {
        guard let p = plan else { return false }
        return day >= 1 && day <= p.currentDay && day <= maxDay(p)
    }

    func jump(to day: Int) {
        guard canJump(to: day) else { return }
        viewDay = day
        selectedTaskID = nil
    }

    func checkIn(_ task: StudyTask) {
        guard var p = plan else { return }
        let day = viewDay
        var done = p.dayDone[String(day)] ?? []
        let newlyDone = !done.contains(task.id)
        if newlyDone {
            done.append(task.id)
            let count = (task.listIndex >= 0 && task.listIndex < p.lists.count) ? p.lists[task.listIndex].count : 0
            recordStudy(kind: task.kind, wordCount: count)
        }
        p.dayDone[String(day)] = done
        state.plans[planKey(for: p.config)] = p
        // 打卡成功要求当天全部词单任务（新学 + 当天所有复习）都完成，只完成其中一项不算打卡。
        let allDone = tasks(forDay: day).allSatisfy { $0.done }
        if allDone {
            markWordCheckedIn()
            if day == maxDay(p) {
                toast = "本日打卡成功，已完成全部学习计划"
            } else if day == p.currentDay {
                // 完成当天全部任务后自动进入下一天；回看历史天完成时只提示打卡成功。
                var np = p
                np.currentDay += 1
                state.plans[planKey(for: p.config)] = np
                viewDay = np.currentDay
                selectedTaskID = nil
                toast = "本日打卡成功"
            } else {
                toast = "本日打卡成功"
            }
        }
        refreshPlanCheckedIn()
        scheduleSave()
    }

    /// 当天计划是否全部完成：真题记录不计入计划打卡。
    func isPlanCheckedIn(record rec: StudyDayRecord?) -> Bool {
        guard let rec else { return false }
        if let value = rec.planCheckedIn { return value }
        // 兼容旧记录：当天有学习记录且没有被标记为未打卡时，视为完成。
        let word = rec.wordCheckedIn
        let grammar = rec.grammarCheckedIn
        return (word == true || grammar == true) && word != false && grammar != false
    }

    /// 每次完成计划内任务后刷新当天的整体打卡状态：只有当天计划里的所有模块都完成才算打卡。
    private func refreshPlanCheckedIn() {
        let key = Self.dayKey()
        let summary = todayPlanSummary()
        let modules = [summary.word, summary.grammar].compactMap { $0 }
        guard !modules.isEmpty else { return }
        var rec = state.studyLog[key] ?? StudyDayRecord()
        if modules.allSatisfy({ $0.isDone }) {
            rec.planCheckedIn = true
        } else if rec.planCheckedIn != true {
            // 已打卡的记录不因当天之后切换计划、继续学新计划而降级。
            rec.planCheckedIn = false
        }
        state.studyLog[key] = rec
    }

    // MARK: Study log (calendar / stats)

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date = Date()) -> String {
        dayFormatter.string(from: date)
    }

    func record(key: String) -> StudyDayRecord? {
        state.studyLog[key]
    }

    private func recordStudy(kind: TaskKind, wordCount: Int) {
        let key = Self.dayKey()
        var rec = state.studyLog[key] ?? StudyDayRecord()
        // 当天有学习记录先标记为未打卡，等当天全部词单任务完成后再由 checkIn 置为 true。
        if rec.wordCheckedIn == nil { rec.wordCheckedIn = false }
        if kind == .learn { rec.learned += wordCount } else { rec.reviewed += wordCount }
        state.studyLog[key] = rec
    }

    /// 当天单词计划的全部任务完成后，标记今日打卡成功。
    private func markWordCheckedIn() {
        let key = Self.dayKey()
        var rec = state.studyLog[key] ?? StudyDayRecord()
        rec.wordCheckedIn = true
        state.studyLog[key] = rec
        markWordPlanCheckedInToday(activePlanKey)
    }

    /// 测试结果：对错计数，并自动调整「不会程度」。
    func recordQuizAnswer(wordID: String, correct: Bool) {
        let key = Self.dayKey()
        var rec = state.studyLog[key] ?? StudyDayRecord()
        if rec.wordCheckedIn == nil { rec.wordCheckedIn = false }
        rec.quizTotal += 1
        rec.wordQuizTotal = (rec.wordQuizTotal ?? 0) + 1
        if correct {
            rec.quizCorrect += 1
            rec.wordQuizCorrect = (rec.wordQuizCorrect ?? 0) + 1
        }
        state.studyLog[key] = rec
        let level = VocabStore.shared.wordInAnyLibrary(wordID)?.l ?? ""
        recordQuizBucket(kind: "word", level: level, correct: correct)
        adjustHardness(wordID: wordID, by: correct ? -1 : 1)
    }

    /// 语法强化测试：与单词测试共用总统计并分别记录分项，按对错调整不熟次数。
    func recordGrammarQuizAnswer(pointID: String, correct: Bool) {
        let key = Self.dayKey()
        var rec = state.studyLog[key] ?? StudyDayRecord()
        if rec.grammarCheckedIn == nil { rec.grammarCheckedIn = false }
        rec.quizTotal += 1
        rec.grammarQuizTotal = (rec.grammarQuizTotal ?? 0) + 1
        if correct {
            rec.quizCorrect += 1
            rec.grammarQuizCorrect = (rec.grammarQuizCorrect ?? 0) + 1
        }
        state.studyLog[key] = rec
        let level = GrammarStore.shared.point(id: pointID)?.level ?? ""
        recordQuizBucket(kind: "grammar", level: level, correct: correct)
        updateGrammarState(pointID) { state in
            state.hardness = max(0, (state.hardness ?? 0) + (correct ? -1 : 1))
        }
    }

    private func recordQuizBucket(kind: String, level: String, correct: Bool) {
        let trimmed = level.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.isEmpty ? "未分级" : trimmed
        let key = "\(kind):\(normalized)"
        var map = state.quizBuckets ?? [:]
        var bucket = map[key] ?? QuizBucket()
        bucket.total += 1
        if correct { bucket.correct += 1 }
        map[key] = bucket
        state.quizBuckets = map
    }

    func quizBuckets() -> [String: QuizBucket] { state.quizBuckets ?? [:] }

    func adjustHardness(wordID: String, by delta: Int) {
        guard delta != 0 else { return }
        updateWordState(wordID) { s in
            s.hardness = max(0, s.hardness + delta)
        }
    }

    func completedDayCount() -> Int {
        guard let p = plan else { return 0 }
        var n = 0
        for d in 1...max(maxDay(p), 1) where dayComplete(d) { n += 1 }
        return n
    }

    // MARK: 已掌握列表 (per list) and 不会程度

    func knownIDs(listIndex: Int) -> [String] {
        plan?.known[String(listIndex)] ?? []
    }

    func knownWords(listIndex: Int) -> [VocabWord] {
        knownIDs(listIndex: listIndex).compactMap { word($0) }
    }

    /// 当前计划所有词单中已掌握的单词 id 集合（全词库搜索统计与筛选使用）。
    func knownWordIDs() -> Set<String> {
        guard let p = plan else { return [] }
        var ids = Set<String>()
        for list in p.known.values {
            ids.formUnion(list)
        }
        return ids
    }

    func markKnown(wordID: String, listIndex: Int) {
        guard var p = plan else { return }
        var arr = p.known[String(listIndex)] ?? []
        arr.removeAll { $0 == wordID }
        arr.insert(wordID, at: 0)
        p.known[String(listIndex)] = arr
        state.plans[planKey(for: p.config)] = p
        // 标记掌握后自动移出生词本，避免已掌握单词仍留在复习清单里。
        if var wordState = state.wordStates[wordID], wordState.starredAt != nil {
            wordState.starredAt = nil
            wordState.meaningOverride = nil
            state.wordStates[wordID] = wordState
        }
        scheduleSave()
    }

    func restoreKnown(wordID: String, listIndex: Int) {
        guard var p = plan else { return }
        var arr = p.known[String(listIndex)] ?? []
        arr.removeAll { $0 == wordID }
        p.known[String(listIndex)] = arr
        state.plans[planKey(for: p.config)] = p
        scheduleSave()
    }

    /// 当前计划中包含该已掌握单词的词单下标（用于搜索 / 词典页取消掌握）。
    func knownListIndex(for wordID: String) -> Int? {
        guard let p = plan else { return nil }
        for (key, ids) in p.known where ids.contains(wordID) {
            if let idx = Int(key) { return idx }
        }
        return nil
    }

    /// 取消已掌握（恢复到对应词单）。
    func cancelKnown(wordID: String) {
        guard let idx = knownListIndex(for: wordID) else { return }
        restoreKnown(wordID: wordID, listIndex: idx)
    }

    func clearHardness(listIndex: Int) {
        guard let p = plan, listIndex >= 0, listIndex < p.lists.count else { return }
        for id in p.lists[listIndex] {
            if var s = state.wordStates[id] {
                s.hardness = 0
                state.wordStates[id] = s
            }
        }
        scheduleSave()
    }

    // MARK: Sorting

    func setSortMode(_ mode: SortMode) {
        guard var p = plan else { return }
        p.sortMode = mode
        if mode == .random {
            p.shuffleSeed = p.shuffleSeed &+ 0x9E3779B97F4A7C15
        }
        state.plans[planKey(for: p.config)] = p
        scheduleSave()
    }

    func visibleWords(forList listIndex: Int) -> [VocabWord] {
        guard let p = plan, listIndex >= 0, listIndex < p.lists.count else { return [] }
        let knownSet = Set(p.known[String(listIndex)] ?? [])
        var arr = p.lists[listIndex].filter { !knownSet.contains($0) }.compactMap { word($0) }
        switch p.sortMode {
        case .initial:
            break
        case .frequency:
            let indexed = Array(arr.enumerated())
            arr = indexed.sorted { a, b in
                let fa = a.element.fr ?? Int.max
                let fb = b.element.fr ?? Int.max
                if fa != fb { return fa < fb }
                return a.offset < b.offset
            }.map { $0.element }
        case .alphabetical:
            arr.sort { $0.k.localizedStandardCompare($1.k) == .orderedAscending }
        case .random:
            var rng = SeededRNG(state: p.shuffleSeed)
            arr = arr.shuffled(using: &rng)
        case .hardFirst:
            let indexed = Array(arr.enumerated())
            arr = indexed.sorted { a, b in
                let ha = hardness(a.element.id)
                let hb = hardness(b.element.id)
                if ha != hb { return ha > hb }
                return a.offset < b.offset
            }.map { $0.element }
        }
        return arr
    }

    // MARK: Helpers

    func planSummary() -> String {
        guard let p = plan else { return "" }
        let count = p.lists.reduce(0) { $0 + $1.count }
        return "\(planTitle(for: p.config)) · \(count) 词 · \(p.config.sequential ? "正序版" : "乱序版") · \(p.lists.count) 个词单"
    }

    // MARK: Grammar progress

    func grammarState(_ id: String) -> GrammarState {
        state.grammarStates?[id] ?? GrammarState()
    }

    func toggleGrammarMastered(_ id: String) {
        var dict = state.grammarStates ?? [:]
        var item = dict[id] ?? GrammarState()
        item.mastered.toggle()
        dict[id] = item
        state.grammarStates = dict
        scheduleSave()
    }

    func toggleGrammarStarred(_ id: String) {
        var dict = state.grammarStates ?? [:]
        var item = dict[id] ?? GrammarState()
        item.starred.toggle()
        item.starredAt = item.starred ? Date() : nil
        dict[id] = item
        state.grammarStates = dict
        scheduleSave()
    }

    func grammarHardness(_ id: String) -> Int {
        state.grammarStates?[id]?.hardness ?? 0
    }

    private func updateGrammarState(_ id: String, _ body: (inout GrammarState) -> Void) {
        var dict = state.grammarStates ?? [:]
        var item = dict[id] ?? GrammarState()
        body(&item)
        dict[id] = item
        state.grammarStates = dict
        scheduleSave()
    }

    func addGrammarHardness(_ id: String) {
        updateGrammarState(id) { $0.hardness = ($0.hardness ?? 0) + 1 }
    }

    func decreaseGrammarHardness(_ id: String) {
        updateGrammarState(id) { $0.hardness = max(0, ($0.hardness ?? 0) - 1) }
    }

    func starredGrammarPoints() -> [GrammarPoint] {
        let map = state.grammarStates ?? [:]
        let all = GrammarStore.shared.allItemsAcrossLibraries
        let order = Dictionary(all.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return all
            .filter { map[$0.id]?.starred ?? false }
            .sorted { lhs, rhs in
                let l = map[lhs.id]?.starredAt ?? .distantPast
                let r = map[rhs.id]?.starredAt ?? .distantPast
                if l != r { return l > r }
                return (order[lhs.id] ?? 0) < (order[rhs.id] ?? 0)
            }
    }

    func masteredGrammarCount(level: String? = nil) -> Int {
        let map = state.grammarStates ?? [:]
        if let level {
            return GrammarStore.shared.points(level: level).reduce(0) { $0 + ((map[$1.id]?.mastered ?? false) ? 1 : 0) }
        }
        return map.values.reduce(0) { $0 + ($1.mastered ? 1 : 0) }
    }

    func starredGrammarCount() -> Int {
        let map = state.grammarStates ?? [:]
        return map.values.reduce(0) { $0 + ($1.starred ? 1 : 0) }
    }

    func clearGrammarProgress() {
        guard state.grammarStates != nil else { return }
        state.grammarStates = nil
        scheduleSave()
    }

    /// 只清除语法掌握记录，保留语法本与不熟次数。
    func clearMasteredGrammar() {
        guard var map = state.grammarStates else { return }
        for (id, var s) in map where s.mastered {
            s.mastered = false
            map[id] = s
        }
        state.grammarStates = map
        scheduleSave()
    }

    /// 只清空语法本（取消全部语法星标），保留掌握记录与不熟次数。
    func clearGrammarBook() {
        guard var map = state.grammarStates else { return }
        for (id, var s) in map where s.starred {
            s.starred = false
            map[id] = s
        }
        state.grammarStates = map
        scheduleSave()
    }

    // MARK: Grammar plan (forgetting curve: day 1 learn + reviews at +1/+2/+4/+7/+15)

    static func grammarPlanKey(for config: GrammarPlanConfig) -> String {
        let library: GrammarLibrary
        if let raw = config.libraryRaw, let lib = GrammarLibrary(rawValue: raw) {
            library = lib
        } else {
            library = .standard
        }
        if let collectionID = config.collectionID {
            return grammarCollectionPlanKey(collectionID: collectionID, library: library)
        }
        return library.planKeyPrefix + config.level
    }

    var grammarPlans: [String: GrammarPlanProgress] { state.grammarPlans ?? [:] }

    var grammarActiveKey: String? {
        let plans = grammarPlans
        if let raw = state.grammarLastKeyRaw, plans[raw] != nil {
            return raw
        }
        return plans.max { $0.value.config.createdAt < $1.value.config.createdAt }?.key
    }

    /// 当前激活的语法计划对应的 JLPT 级别（合集计划或无级别返回 nil）；键可跨标准 / 扩展库。
    var grammarActiveLevel: String? {
        guard let key = grammarActiveKey else { return nil }
        let prefix = Self.extendedPrefix
        let rest = key.hasPrefix(prefix) ? String(key.dropFirst(prefix.count)) : key
        if rest.hasPrefix(Self.collectionPrefix) { return nil }
        return GrammarStore.shared.levels.contains(rest) ? rest : nil
    }

    var grammarPlan: GrammarPlanProgress? {
        guard let key = grammarActiveKey else { return nil }
        return state.grammarPlans?[key]
    }

    func grammarPlan(forKey key: String) -> GrammarPlanProgress? { state.grammarPlans?[key] }

    func grammarPlan(forCollection collectionID: String, library: GrammarLibrary? = nil) -> GrammarPlanProgress? {
        let lib = library ?? grammarLibrary
        return grammarPlan(forKey: Self.grammarCollectionPlanKey(collectionID: collectionID, library: lib))
    }

    func grammarPlanTitle(for config: GrammarPlanConfig) -> String {
        let lib = GrammarLibrary(rawValue: config.libraryRaw ?? "") ?? .standard
        if let collectionID = config.collectionID,
           let collection = GrammarStore.shared.collection(id: collectionID, library: lib) {
            return collection.name
        }
        return config.level == GrammarStore.unleveledTag ? "其他语法" : "语法 \(config.level)"
    }

    /// 当前语法计划来源说明。
    var grammarActiveSourceNote: String {
        guard let p = grammarPlan else { return "" }
        return grammarSourceNote(for: p.config)
    }

    func grammarSourceNote(for config: GrammarPlanConfig) -> String {
        let lib = GrammarLibrary(rawValue: config.libraryRaw ?? "") ?? .standard
        if let collectionID = config.collectionID,
           let collection = GrammarStore.shared.collection(id: collectionID, library: lib) {
            let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (lib == .standard ? "精选合集" : "词书")
            return "\(lib.title) · \(kind)"
        }
        return "\(lib.title) · JLPT 分级"
    }

    struct GrammarPlanEntry: Identifiable {
        let key: String
        let title: String
        let subtitle: String
        let plan: GrammarPlanProgress
        let order: Int
        var id: String { key }
        var pointCount: Int { plan.lists.reduce(0) { $0 + $1.count } }
    }

    /// 计划库中的语法计划条目：跨标准 / 扩展两套语法库与全部词书合集。
    func grammarPlanEntries() -> [GrammarPlanEntry] {
        var entries: [GrammarPlanEntry] = []
        for (libIndex, library) in GrammarLibrary.allCases.enumerated() {
            let base = libIndex * 1000
            for (idx, level) in library.levels.enumerated() {
                let key = library.planKeyPrefix + level
                if let p = grammarPlans[key] {
                    let title = level == GrammarStore.unleveledTag ? "其他语法" : "语法 \(level)"
                    let subtitle = "\(library.title) · JLPT 分级"
                    entries.append(GrammarPlanEntry(key: key, title: title, subtitle: subtitle, plan: p, order: base + idx))
                }
            }
            for (idx, collection) in GrammarStore.shared.collections(for: library).enumerated() {
                let key = Self.grammarCollectionPlanKey(collectionID: collection.id, library: library)
                if let p = grammarPlans[key] {
                    let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
                    let subtitle = "\(library.title) · \(kind)"
                    entries.append(GrammarPlanEntry(key: key, title: collection.name, subtitle: subtitle, plan: p, order: base + 100 + idx))
                }
            }
        }
        return entries.sorted { $0.order < $1.order }
    }

    private func storeGrammarPlan(_ p: GrammarPlanProgress, key: String) {
        var dict = state.grammarPlans ?? [:]
        dict[key] = p
        state.grammarPlans = dict
        state.grammarLastKeyRaw = key
    }

    func switchGrammarPlan(key: String, deferToTomorrow: Bool = false) {
        guard var p = grammarPlans[key] else { return }
        if deferToTomorrow {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            p.startDate = Self.dayKey(tomorrow)
        } else if let start = p.startDate, start > Self.dayKey() {
            p.startDate = nil
        }
        var dict = state.grammarPlans ?? [:]
        dict[key] = p
        state.grammarPlans = dict
        state.grammarLastKeyRaw = key
        applySelectedGrammarLibrary(Self.grammarLibrary(forPlanKey: key))
        grammarViewDay = deferToTomorrow ? 1 : min(max(1, p.currentDay), grammarMaxDay(p))
        grammarSelectedTaskID = nil
        saveNow()
    }

    /// 删除指定语法计划；删除当前计划时自动切到最近创建的其他计划（可跨库）。
    func deleteGrammarPlan(key: String) {
        guard var dict = state.grammarPlans, dict[key] != nil else { return }
        dict.removeValue(forKey: key)
        state.grammarPlans = dict
        if state.grammarLastKeyRaw == key { state.grammarLastKeyRaw = nil }
        if let next = dict.max(by: { $0.value.config.createdAt < $1.value.config.createdAt }) {
            state.grammarLastKeyRaw = next.key
            applySelectedGrammarLibrary(Self.grammarLibrary(forPlanKey: next.key))
        }
        if let active = grammarPlan {
            grammarViewDay = min(max(1, active.currentDay), grammarMaxDay(active))
        } else {
            grammarViewDay = 1
        }
        grammarSelectedTaskID = nil
        saveNow()
    }

    func grammarMaxDay(_ p: GrammarPlanProgress) -> Int {
        p.lists.count + (p.config.effectiveReviewOffsets.max() ?? 15)
    }

    @discardableResult
    func startGrammarPlan(level: String, totalLists: Int, sequential: Bool, reviewOffsets: [Int]? = nil, library: GrammarLibrary? = nil) -> Bool {
        let lib = library ?? grammarLibrary
        return makeGrammarPlan(
            points: GrammarStore.shared.points(level: level, library: lib),
            level: level,
            collectionID: nil,
            totalLists: totalLists,
            sequential: sequential,
            reviewOffsets: reviewOffsets,
            library: lib
        )
    }

    /// 用语法合集 / 词书创建（或重开）语法计划；其他计划原样保留。
    @discardableResult
    func startGrammarCollectionPlan(collectionID: String, totalLists: Int = 15, sequential: Bool = false, reviewOffsets: [Int]? = nil, library: GrammarLibrary? = nil) -> Bool {
        let lib = library ?? grammarLibrary
        guard let collection = GrammarStore.shared.collection(id: collectionID, library: lib) else { return false }
        let points = GrammarStore.shared.points(ids: collection.ids, library: lib)
        return makeGrammarPlan(
            points: points,
            level: GrammarStore.allLevelTag,
            collectionID: collectionID,
            totalLists: totalLists,
            sequential: sequential,
            reviewOffsets: reviewOffsets,
            library: lib
        )
    }

    private func makeGrammarPlan(
        points all: [GrammarPoint],
        level: String,
        collectionID: String?,
        totalLists: Int,
        sequential: Bool,
        reviewOffsets: [Int]?,
        library: GrammarLibrary
    ) -> Bool {
        guard !all.isEmpty else { return false }
        let now = Date()
        let seed = UInt64(now.timeIntervalSince1970 * 1000) ^ UInt64.random(in: 0...UInt64.max)
        let ordered: [GrammarPoint]
        if sequential {
            ordered = all
        } else {
            var rng = SeededRNG(state: seed)
            ordered = all.shuffled(using: &rng)
        }
        let n = max(1, min(totalLists, ordered.count))
        let per = Int(ceil(Double(ordered.count) / Double(n)))
        var lists: [[String]] = []
        var i = 0
        while i < ordered.count {
            let j = min(i + per, ordered.count)
            lists.append(ordered[i..<j].map { $0.id })
            i = j
        }
        var config = GrammarPlanConfig(
            level: level,
            totalLists: n,
            sequential: sequential,
            seed: seed,
            createdAt: now
        )
        config.collectionID = collectionID
        config.libraryRaw = library == .extended ? GrammarLibrary.extended.rawValue : nil
        if let reviewOffsets, !reviewOffsets.isEmpty {
            config.customReviewOffsets = reviewOffsets
        }
        let plan = GrammarPlanProgress(
            config: config,
            lists: lists,
            dayDone: [:],
            currentDay: 1,
            sortMode: .initial,
            shuffleSeed: seed &+ 0x517CC1B727220A95
        )
        storeGrammarPlan(plan, key: Self.grammarPlanKey(for: config))
        applySelectedGrammarLibrary(library)
        grammarViewDay = 1
        grammarSelectedTaskID = nil
        saveNow()
        return true
    }

    func restartGrammarPlan() {
        guard let p = grammarPlan else { return }
        let lib = GrammarLibrary(rawValue: p.config.libraryRaw ?? "") ?? .standard
        if let collectionID = p.config.collectionID {
            startGrammarCollectionPlan(
                collectionID: collectionID,
                totalLists: p.config.totalLists,
                sequential: p.config.sequential,
                reviewOffsets: p.config.customReviewOffsets,
                library: lib
            )
        } else {
            startGrammarPlan(
                level: p.config.level,
                totalLists: p.config.totalLists,
                sequential: p.config.sequential,
                reviewOffsets: p.config.customReviewOffsets,
                library: lib
            )
        }
    }

    /// 清除当前语法计划；其他语法计划保留，并自动切到最近创建的计划。
    func clearGrammarPlan() {
        guard let key = grammarActiveKey else { return }
        deleteGrammarPlan(key: key)
    }

    func grammarTasks(forDay day: Int) -> [GrammarTask] {
        guard let p = grammarPlan, day >= 1 else { return [] }
        let done = Set(p.dayDone[String(day)] ?? [])
        var result: [GrammarTask] = []
        if day <= p.lists.count, !p.lists[day - 1].isEmpty {
            result.append(GrammarTask(id: "n", kind: .learn, listIndex: day - 1, done: done.contains("n")))
        }
        for offset in p.config.effectiveReviewOffsets {
            let listNumber = day - offset
            guard listNumber >= 1, listNumber <= p.lists.count, !p.lists[listNumber - 1].isEmpty else { continue }
            let key = "r-\(listNumber)"
            result.append(GrammarTask(id: key, kind: .review, listIndex: listNumber - 1, done: done.contains(key)))
        }
        return result
    }

    var grammarTasksForViewDay: [GrammarTask] { grammarTasks(forDay: grammarViewDay) }

    var currentGrammarTask: GrammarTask? {
        let list = grammarTasksForViewDay
        if let id = grammarSelectedTaskID, let task = list.first(where: { $0.id == id }) { return task }
        return list.first
    }

    func selectGrammarTask(_ task: GrammarTask) {
        grammarSelectedTaskID = task.id
    }

    var grammarSortMode: SortMode {
        grammarPlan?.sortMode ?? .initial
    }

    func setGrammarSortMode(_ mode: SortMode) {
        guard var p = grammarPlan, let key = grammarActiveKey else { return }
        p.sortMode = mode
        if mode == .random {
            p.shuffleSeed = (p.shuffleSeed ?? p.config.seed) &+ 0x9E3779B97F4A7C15
        }
        storeGrammarPlan(p, key: key)
        scheduleSave()
    }

    /// 当前语法任务的可见条目，按「初始 / 句型 / 随机 / 不熟优先」排序。
    func grammarVisiblePoints(for task: GrammarTask) -> [GrammarPoint] {
        guard let p = grammarPlan, task.listIndex >= 0, task.listIndex < p.lists.count else { return [] }
        var arr = p.lists[task.listIndex].compactMap { GrammarStore.shared.point(id: $0) }
        switch p.sortMode ?? .initial {
        case .initial, .frequency:
            // 语法没有词频数据，按词频排序时保持初始顺序
            break
        case .alphabetical:
            arr.sort { $0.pattern.localizedStandardCompare($1.pattern) == .orderedAscending }
        case .random:
            var rng = SeededRNG(state: p.shuffleSeed ?? p.config.seed)
            arr = arr.shuffled(using: &rng)
        case .hardFirst:
            let indexed = Array(arr.enumerated())
            arr = indexed.sorted { a, b in
                let ha = grammarHardness(a.element.id)
                let hb = grammarHardness(b.element.id)
                if ha != hb { return ha > hb }
                return a.offset < b.offset
            }.map { $0.element }
        }
        return arr
    }

    func grammarDayComplete(_ day: Int) -> Bool {
        let list = grammarTasks(forDay: day)
        return !list.isEmpty && list.allSatisfy { $0.done }
    }

    /// 语法页对应提示：完成当天后自动进入下一天，尚未开始新一天任务。
    var isViewingNextGrammarDay: Bool {
        guard let p = grammarPlan, grammarViewDay == p.currentDay, p.currentDay > 1 else { return false }
        guard grammarDayComplete(p.currentDay - 1) else { return false }
        return (p.dayDone[String(p.currentDay)] ?? []).isEmpty
    }

    var canGoNextGrammarDay: Bool {
        guard let p = grammarPlan else { return false }
        // 回看已完成的历史天时，允许向后翻回 currentDay。
        if grammarViewDay < p.currentDay { return true }
        return grammarViewDay == p.currentDay
            && grammarDayComplete(p.currentDay)
            && p.currentDay < grammarMaxDay(p)
    }

    func goNextGrammarDay() {
        guard let p = grammarPlan else { return }
        if grammarViewDay < p.currentDay {
            grammarViewDay += 1
            grammarSelectedTaskID = nil
            return
        }
        guard let key = grammarActiveKey, canGoNextGrammarDay else { return }
        var np = p
        np.currentDay += 1
        storeGrammarPlan(np, key: key)
        grammarViewDay = np.currentDay
        grammarSelectedTaskID = nil
        scheduleSave()
    }

    func goPrevGrammarDay() {
        guard grammarViewDay > 1 else { return }
        grammarViewDay -= 1
        grammarSelectedTaskID = nil
    }

    func grammarCanJump(to day: Int) -> Bool {
        guard let p = grammarPlan else { return false }
        return day >= 1 && day <= p.currentDay && day <= grammarMaxDay(p)
    }

    func grammarJump(to day: Int) {
        guard grammarCanJump(to: day) else { return }
        grammarViewDay = day
        grammarSelectedTaskID = nil
    }

    func grammarCompletedDayCount() -> Int {
        guard let p = grammarPlan else { return 0 }
        var count = 0
        for day in 1...max(grammarMaxDay(p), 1) where grammarDayComplete(day) {
            count += 1
        }
        return count
    }

    func grammarPlanSummary() -> String {
        guard let p = grammarPlan else { return "" }
        let total = p.lists.reduce(0) { $0 + $1.count }
        return "\(grammarPlanTitle(for: p.config)) · \(total) 条 · \(p.config.sequential ? "正序版" : "乱序版") · \(p.lists.count) 组"
    }

    func checkInGrammar(_ task: GrammarTask) {
        guard var p = grammarPlan, let planKey = grammarActiveKey else { return }
        let day = grammarViewDay
        var done = p.dayDone[String(day)] ?? []
        let newlyDone = !done.contains(task.id)
        if newlyDone {
            done.append(task.id)
            let count = (task.listIndex >= 0 && task.listIndex < p.lists.count) ? p.lists[task.listIndex].count : 0
            recordGrammarStudy(kind: task.kind, count: count)
        }
        p.dayDone[String(day)] = done
        storeGrammarPlan(p, key: planKey)
        // 与记单词一致：当天全部语法任务（新学 + 当天所有复习）都完成才算打卡成功。
        let allDone = grammarTasks(forDay: day).allSatisfy { $0.done }
        if allDone {
            markGrammarCheckedIn()
            if day == grammarMaxDay(p) {
                toast = "本日打卡成功，已完成全部语法计划"
            } else if day == p.currentDay {
                // 完成当天全部任务后自动进入下一天；回看历史天完成时只提示打卡成功。
                var np = p
                np.currentDay += 1
                storeGrammarPlan(np, key: planKey)
                grammarViewDay = np.currentDay
                grammarSelectedTaskID = nil
                toast = "本日打卡成功"
            } else {
                toast = "本日打卡成功"
            }
        }
        refreshPlanCheckedIn()
        scheduleSave()
    }

    private func recordGrammarStudy(kind: TaskKind, count: Int) {
        let key = Self.dayKey()
        var rec = state.studyLog[key] ?? StudyDayRecord()
        // 当天有学习记录先标记为未打卡，等当天全部语法任务完成后再由 checkInGrammar 置为 true。
        if rec.grammarCheckedIn == nil { rec.grammarCheckedIn = false }
        if kind == .learn {
            rec.grammarLearned = (rec.grammarLearned ?? 0) + count
        } else {
            rec.grammarReviewed = (rec.grammarReviewed ?? 0) + count
        }
        state.studyLog[key] = rec
    }

    /// 当天语法计划的全部任务完成后，标记今日打卡成功。
    private func markGrammarCheckedIn() {
        let key = Self.dayKey()
        var rec = state.studyLog[key] ?? StudyDayRecord()
        rec.grammarCheckedIn = true
        state.studyLog[key] = rec
        markGrammarPlanCheckedInToday(grammarActiveKey)
    }

    // MARK: - 桌面角标

    /// 今日剩余学习任务组数；全部完成后为 0。
    private var remainingTaskGroupCount: Int {
        let summary = todayPlanSummary()
        return summary.hasTasks ? max(0, summary.totalTasks - summary.completedTasks) : 0
    }

    /// 状态变化后仅在剩余任务数变化时刷新角标。
    private func syncBadgeIfNeeded() {
        guard lastBadgeCount != remainingTaskGroupCount else { return }
        syncAppBadge()
    }

    /// 同步桌面角标：数字为今日剩余学习任务组数，全部完成后自动清零。
    func syncAppBadge(requestPermission: Bool = false, completion: ((Bool) -> Void)? = nil) {
        let remaining = remainingTaskGroupCount
        lastBadgeCount = remaining
        let enabled = settings.appBadgeEnabledValue
        NotificationService.shared.updateBadge(
            count: remaining,
            enabled: enabled,
            requestAuthorization: requestPermission
        ) { granted in
            DispatchQueue.main.async { completion?(granted) }
        }
    }

    func setAppBadgeEnabled(_ enabled: Bool, completion: ((Bool) -> Void)? = nil) {
        updateSettings { $0.appBadgeEnabled = enabled }
        if enabled {
            syncAppBadge(requestPermission: true, completion: completion)
        } else {
            syncAppBadge(requestPermission: false, completion: completion)
        }
    }

}
