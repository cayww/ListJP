import Foundation
import SQLite3
import os

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
private let sqliteLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "NihonList", category: "SQLite")

/// 基于 SQLite 的持久化层：保存学习数据（settings / 单词状态 / 计划 / 打卡 / 语法状态 /
/// 考试记录 / 学习时长 / 测试统计 / 练习作答等）与 AI 释义缓存。每个表的主键用业务 ID，所有写入在同一事务内完成；
/// 各方法通过内部串行队列串行化，可从任意线程调用。
/// 所有访问都在内部串行队列上执行，可安全跨线程传递引用。
final class SQLiteDatabase: @unchecked Sendable {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.cay.nihonlist.sqlite")

    init(url: URL) {
        if sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            if let db { sqlite3_close_v2(db) }
            db = nil
            return
        }
        exec("PRAGMA journal_mode=WAL;")
        exec("PRAGMA synchronous=NORMAL;")
        exec("PRAGMA busy_timeout=5000;")
        createSchema()
    }

    deinit {
        if let db {
            sqlite3_close_v2(db)
        }
    }

    // MARK: - Schema

    private func createSchema() {
        let sql = """
        CREATE TABLE IF NOT EXISTS meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS settings (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            json TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS word_states (
            word_id TEXT PRIMARY KEY,
            hardness INTEGER NOT NULL DEFAULT 0,
            starred_at REAL,
            meaning_override TEXT
        );
        CREATE TABLE IF NOT EXISTS plans (
            plan_key TEXT PRIMARY KEY,
            current_day INTEGER NOT NULL,
            json TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS grammar_states (
            point_id TEXT PRIMARY KEY,
            mastered INTEGER NOT NULL DEFAULT 0,
            starred INTEGER NOT NULL DEFAULT 0,
            hardness INTEGER
        );
        CREATE TABLE IF NOT EXISTS grammar_plans (
            plan_key TEXT PRIMARY KEY,
            current_day INTEGER NOT NULL,
            json TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS study_log (
            day_key TEXT PRIMARY KEY,
            json TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS ai_explanations (
            kind TEXT NOT NULL,
            item_id TEXT NOT NULL,
            content TEXT NOT NULL,
            provider TEXT,
            model TEXT,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (kind, item_id)
        );
        CREATE TABLE IF NOT EXISTS wrong_book (
            id TEXT PRIMARY KEY,
            json TEXT NOT NULL,
            sort_order INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS notes (
            note_key TEXT PRIMARY KEY,
            json TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS sentence_analyses (
            sentence TEXT PRIMARY KEY,
            json TEXT NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS exam_records (
            id TEXT PRIMARY KEY,
            json TEXT NOT NULL,
            finished_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS study_sessions (
            id TEXT PRIMARY KEY,
            json TEXT NOT NULL,
            started_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS quiz_buckets (
            bucket_key TEXT PRIMARY KEY,
            json TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS exam_answers (
            exam_id TEXT NOT NULL,
            question_id TEXT NOT NULL,
            option_index INTEGER NOT NULL,
            PRIMARY KEY (exam_id, question_id)
        );
        """
        exec(sql)
    }

    // MARK: - Public API

    /// 读取完整状态；数据库尚未写入过（全新安装或首次迁移前）返回 nil。
    func loadState() -> PersistedState? {
        queue.sync {
            guard db != nil else { return nil }
            guard metaValue("schema_version") != nil else { return nil }

            var state = PersistedState()
            if let json = singleText("SELECT json FROM settings WHERE id = 1"),
               let settings = decodeJSON(AppSettings.self, from: json) {
                state.settings = settings
            }
            state.lastLevelRaw = metaValue("last_level_raw")
            state.grammarLastKeyRaw = metaValue("grammar_last_key_raw")

            if let stmt = prepare("SELECT word_id, hardness, starred_at, meaning_override FROM word_states") {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let id = columnText(stmt, 0) ?? ""
                    var ws = WordState()
                    ws.hardness = columnInt(stmt, 1)
                    ws.starredAt = columnDate(stmt, 2)
                    ws.meaningOverride = columnText(stmt, 3)
                    state.wordStates[id] = ws
                }
                sqlite3_finalize(stmt)
            }

            if let stmt = prepare("SELECT plan_key, json FROM plans") {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let key = columnText(stmt, 0),
                       let json = columnText(stmt, 1),
                       let plan = decodeJSON(PlanProgress.self, from: json) {
                        state.plans[key] = plan
                    }
                }
                sqlite3_finalize(stmt)
            }

            if let stmt = prepare("SELECT point_id, mastered, starred, hardness FROM grammar_states") {
                var map: [String: GrammarState] = [:]
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let id = columnText(stmt, 0) ?? ""
                    var gs = GrammarState()
                    gs.mastered = columnInt(stmt, 1) != 0
                    gs.starred = columnInt(stmt, 2) != 0
                    gs.hardness = columnOptionalInt(stmt, 3)
                    map[id] = gs
                }
                sqlite3_finalize(stmt)
                if !map.isEmpty { state.grammarStates = map }
            }

            if let stmt = prepare("SELECT plan_key, json FROM grammar_plans") {
                var map: [String: GrammarPlanProgress] = [:]
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let key = columnText(stmt, 0),
                       let json = columnText(stmt, 1),
                       let plan = decodeJSON(GrammarPlanProgress.self, from: json) {
                        map[key] = plan
                    }
                }
                sqlite3_finalize(stmt)
                if !map.isEmpty { state.grammarPlans = map }
            }

            if let stmt = prepare("SELECT day_key, json FROM study_log") {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let key = columnText(stmt, 0),
                       let json = columnText(stmt, 1),
                       let record = decodeJSON(StudyDayRecord.self, from: json) {
                        state.studyLog[key] = record
                    }
                }
                sqlite3_finalize(stmt)
            }

            if let stmt = prepare("SELECT kind, item_id, content, provider, model, created_at, updated_at FROM ai_explanations") {
                var map: [String: AIExplanation] = [:]
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let kind = columnText(stmt, 0) ?? ""
                    let itemID = columnText(stmt, 1) ?? ""
                    let content = columnText(stmt, 2) ?? ""
                    let createdAt = columnDate(stmt, 5) ?? Date()
                    let updatedAt = columnDate(stmt, 6) ?? createdAt
                    map["\(kind):\(itemID)"] = AIExplanation(
                        content: content,
                        provider: columnText(stmt, 3),
                        model: columnText(stmt, 4),
                        createdAt: createdAt,
                        updatedAt: updatedAt
                    )
                }
                sqlite3_finalize(stmt)
                if !map.isEmpty { state.aiExplanations = map }
            }

            if let stmt = prepare("SELECT json FROM wrong_book ORDER BY sort_order ASC") {
                var entries: [WrongBookEntry] = []
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let entry = decodeJSON(WrongBookEntry.self, from: columnText(stmt, 0)) {
                        entries.append(entry)
                    }
                }
                sqlite3_finalize(stmt)
                if !entries.isEmpty { state.wrongBook = entries }
            }

            // 个人笔记（文字 + 手写墨迹）：键为 `word:<id>` / `grammar:<id>` / `exam:<examID>:<questionID>`。
            if let stmt = prepare("SELECT note_key, json FROM notes") {
                var map: [String: UserNote] = [:]
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let key = columnText(stmt, 0),
                       let note = decodeJSON(UserNote.self, from: columnText(stmt, 1)) {
                        map[key] = note
                    }
                }
                sqlite3_finalize(stmt)
                if !map.isEmpty { state.notes = map }
            }

            // 句子结构解析历史记录。
            if let stmt = prepare("SELECT json FROM sentence_analyses ORDER BY updated_at DESC") {
                var map: [String: SentenceAnalysisRecord] = [:]
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let record = decodeJSON(SentenceAnalysisRecord.self, from: columnText(stmt, 0)) {
                        map[record.sentence] = record
                    }
                }
                sqlite3_finalize(stmt)
                if !map.isEmpty { state.sentenceAnalyses = map }
            }

            // 考试记录（含评卷用逐题作答快照）。
            if let stmt = prepare("SELECT json FROM exam_records ORDER BY finished_at DESC") {
                var records: [ExamRecord] = []
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let record = decodeJSON(ExamRecord.self, from: columnText(stmt, 0)) {
                        records.append(record)
                    }
                }
                sqlite3_finalize(stmt)
                if !records.isEmpty { state.examRecords = records }
            }

            // 学习会话时长记录。
            if let stmt = prepare("SELECT json FROM study_sessions ORDER BY started_at ASC") {
                var sessions: [StudySession] = []
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let session = decodeJSON(StudySession.self, from: columnText(stmt, 0)) {
                        sessions.append(session)
                    }
                }
                sqlite3_finalize(stmt)
                if !sessions.isEmpty { state.studySessions = sessions }
            }

            // 测试强弱项累计。
            if let stmt = prepare("SELECT bucket_key, json FROM quiz_buckets") {
                var buckets: [String: QuizBucket] = [:]
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let key = columnText(stmt, 0),
                       let bucket = decodeJSON(QuizBucket.self, from: columnText(stmt, 1)) {
                        buckets[key] = bucket
                    }
                }
                sqlite3_finalize(stmt)
                if !buckets.isEmpty { state.quizBuckets = buckets }
            }

            return state
        }
    }

    /// 将完整状态写入 SQLite（单事务全量替换）。任一步失败即回滚并保留旧数据。
    @discardableResult
    func saveState(_ state: PersistedState) -> Bool {
        queue.sync {
            guard db != nil else { return false }
            guard exec("BEGIN IMMEDIATE TRANSACTION;") else { return false }
            do {
                try writeAll(state)
                guard exec("COMMIT;") else {
                    throw SQLiteError.statementFailed("COMMIT 失败：\(lastErrorMessage())")
                }
                return true
            } catch {
                sqliteLogger.error("saveState 失败，已回滚：\(error.localizedDescription, privacy: .public)")
                exec("ROLLBACK;")
                return false
            }
        }
    }

    /// 在已开启的事务内写入全部表；任一步出错抛出，由调用方回滚。
    private func writeAll(_ state: PersistedState) throws {
        try run("INSERT OR REPLACE INTO settings (id, json) VALUES (1, ?)") { stmt in
            bindText(stmt, 1, try encodeJSONStrict(state.settings))
            try step(stmt)
        }

        try execChecked("DELETE FROM meta;")
        try setMetaChecked("schema_version", "1")
        if let raw = state.lastLevelRaw { try setMetaChecked("last_level_raw", raw) }
        if let raw = state.grammarLastKeyRaw { try setMetaChecked("grammar_last_key_raw", raw) }

        try execChecked("DELETE FROM word_states;")
        try run("INSERT INTO word_states (word_id, hardness, starred_at, meaning_override) VALUES (?, ?, ?, ?)") { stmt in
            for (id, ws) in state.wordStates {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bindText(stmt, 1, id)
                bindInt(stmt, 2, ws.hardness)
                bindDate(stmt, 3, ws.starredAt)
                bindText(stmt, 4, ws.meaningOverride)
                try step(stmt)
            }
        }

        try execChecked("DELETE FROM plans;")
        try run("INSERT INTO plans (plan_key, current_day, json) VALUES (?, ?, ?)") { stmt in
            for (key, plan) in state.plans {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bindText(stmt, 1, key)
                bindInt(stmt, 2, plan.currentDay)
                bindText(stmt, 3, try encodeJSONStrict(plan))
                try step(stmt)
            }
        }

        try execChecked("DELETE FROM grammar_states;")
        if let grammarStates = state.grammarStates {
            try run("INSERT INTO grammar_states (point_id, mastered, starred, hardness) VALUES (?, ?, ?, ?)") { stmt in
                for (id, gs) in grammarStates {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, id)
                    bindInt(stmt, 2, gs.mastered ? 1 : 0)
                    bindInt(stmt, 3, gs.starred ? 1 : 0)
                    bindOptionalInt(stmt, 4, gs.hardness)
                    try step(stmt)
                }
            }
        }

        try execChecked("DELETE FROM grammar_plans;")
        if let grammarPlans = state.grammarPlans {
            try run("INSERT INTO grammar_plans (plan_key, current_day, json) VALUES (?, ?, ?)") { stmt in
                for (key, plan) in grammarPlans {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, key)
                    bindInt(stmt, 2, plan.currentDay)
                    bindText(stmt, 3, try encodeJSONStrict(plan))
                    try step(stmt)
                }
            }
        }

        try execChecked("DELETE FROM study_log;")
        try run("INSERT INTO study_log (day_key, json) VALUES (?, ?)") { stmt in
            for (key, record) in state.studyLog {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bindText(stmt, 1, key)
                bindText(stmt, 2, try encodeJSONStrict(record))
                try step(stmt)
            }
        }

        try execChecked("DELETE FROM ai_explanations;")
        if let explanations = state.aiExplanations {
            try run("INSERT OR REPLACE INTO ai_explanations (kind, item_id, content, provider, model, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)") { stmt in
                for (cacheKey, item) in explanations {
                    let parts = cacheKey.split(separator: ":", maxSplits: 1).map(String.init)
                    let kind = parts.count > 1 ? parts[0] : ""
                    let itemID = parts.count > 1 ? parts[1] : cacheKey
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, kind)
                    bindText(stmt, 2, itemID)
                    bindText(stmt, 3, item.content)
                    bindText(stmt, 4, item.provider)
                    bindText(stmt, 5, item.model)
                    bindDate(stmt, 6, item.createdAt)
                    bindDate(stmt, 7, item.updatedAt)
                    try step(stmt)
                }
            }
        }

        try execChecked("DELETE FROM wrong_book;")
        if let entries = state.wrongBook {
            try run("INSERT INTO wrong_book (id, json, sort_order) VALUES (?, ?, ?)") { stmt in
                for (index, entry) in entries.enumerated() {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, entry.id)
                    bindText(stmt, 2, try encodeJSONStrict(entry))
                    bindInt(stmt, 3, index)
                    try step(stmt)
                }
            }
        }

        try execChecked("DELETE FROM notes;")
        if let notes = state.notes {
            try run("INSERT OR REPLACE INTO notes (note_key, json) VALUES (?, ?)") { stmt in
                for (key, note) in notes {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, key)
                    bindText(stmt, 2, try encodeJSONStrict(note))
                    try step(stmt)
                }
            }
        }

        try execChecked("DELETE FROM sentence_analyses;")
        if let records = state.sentenceAnalyses {
            try run("INSERT OR REPLACE INTO sentence_analyses (sentence, json, updated_at) VALUES (?, ?, ?)") { stmt in
                for record in records.values {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, record.sentence)
                    bindText(stmt, 2, try encodeJSONStrict(record))
                    bindDate(stmt, 3, record.updatedAt)
                    try step(stmt)
                }
            }
        }

        try execChecked("DELETE FROM exam_records;")
        if let records = state.examRecords {
            try run("INSERT OR REPLACE INTO exam_records (id, json, finished_at) VALUES (?, ?, ?)") { stmt in
                for record in records {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, record.id)
                    bindText(stmt, 2, try encodeJSONStrict(record))
                    bindDate(stmt, 3, record.finishedAt)
                    try step(stmt)
                }
            }
        }

        try execChecked("DELETE FROM study_sessions;")
        if let sessions = state.studySessions {
            try run("INSERT OR REPLACE INTO study_sessions (id, json, started_at) VALUES (?, ?, ?)") { stmt in
                for session in sessions {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, session.id)
                    bindText(stmt, 2, try encodeJSONStrict(session))
                    bindDate(stmt, 3, session.startedAt)
                    try step(stmt)
                }
            }
        }

        try execChecked("DELETE FROM quiz_buckets;")
        if let buckets = state.quizBuckets {
            try run("INSERT OR REPLACE INTO quiz_buckets (bucket_key, json) VALUES (?, ?)") { stmt in
                for (key, bucket) in buckets {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, key)
                    bindText(stmt, 2, try encodeJSONStrict(bucket))
                    try step(stmt)
                }
            }
        }
    }

    // MARK: - 真题练习作答（独立于 PersistedState）

    /// 读取练习 / 模考作答：`examID → questionID → 选项下标`。
    func loadExamAnswers() -> [String: [String: Int]] {
        queue.sync {
            guard db != nil else { return [:] }
            var answers: [String: [String: Int]] = [:]
            if let stmt = prepare("SELECT exam_id, question_id, option_index FROM exam_answers") {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    guard let examID = columnText(stmt, 0),
                          let questionID = columnText(stmt, 1) else { continue }
                    answers[examID, default: [:]][questionID] = Int(sqlite3_column_int64(stmt, 2))
                }
                sqlite3_finalize(stmt)
            }
            return answers
        }
    }

    /// 单题作答增量写入，避免每次点选都重写整张表。
    @discardableResult
    func saveExamAnswer(examID: String, questionID: String, option: Int) -> Bool {
        queue.sync {
            guard db != nil else { return false }
            do {
                try run("INSERT OR REPLACE INTO exam_answers (exam_id, question_id, option_index) VALUES (?, ?, ?)") { stmt in
                    bindText(stmt, 1, examID)
                    bindText(stmt, 2, questionID)
                    bindInt(stmt, 3, option)
                    try step(stmt)
                }
                return true
            } catch {
                sqliteLogger.error("saveExamAnswer 失败：\(error.localizedDescription, privacy: .public)")
                return false
            }
        }
    }

    /// 删除某套试卷的全部练习作答。
    @discardableResult
    func deleteExamAnswers(examID: String) -> Bool {
        queue.sync {
            guard db != nil else { return false }
            do {
                try run("DELETE FROM exam_answers WHERE exam_id = ?") { stmt in
                    bindText(stmt, 1, examID)
                    try step(stmt)
                }
                return true
            } catch {
                sqliteLogger.error("deleteExamAnswers 失败：\(error.localizedDescription, privacy: .public)")
                return false
            }
        }
    }

    /// 清空全部练习作答。
    @discardableResult
    func deleteAllExamAnswers() -> Bool {
        queue.sync {
            guard db != nil else { return false }
            do {
                try execChecked("DELETE FROM exam_answers;")
                return true
            } catch {
                sqliteLogger.error("deleteAllExamAnswers 失败：\(error.localizedDescription, privacy: .public)")
                return false
            }
        }
    }

    /// 全量替换练习 / 模考作答（单事务）。
    @discardableResult
    func saveExamAnswers(_ answers: [String: [String: Int]]) -> Bool {
        queue.sync {
            guard db != nil else { return false }
            guard exec("BEGIN IMMEDIATE TRANSACTION;") else { return false }
            do {
                try execChecked("DELETE FROM exam_answers;")
                try run("INSERT OR REPLACE INTO exam_answers (exam_id, question_id, option_index) VALUES (?, ?, ?)") { stmt in
                    for (examID, map) in answers {
                        for (questionID, option) in map {
                            sqlite3_reset(stmt)
                            sqlite3_clear_bindings(stmt)
                            bindText(stmt, 1, examID)
                            bindText(stmt, 2, questionID)
                            bindInt(stmt, 3, option)
                            try step(stmt)
                        }
                    }
                }
                guard exec("COMMIT;") else {
                    throw SQLiteError.statementFailed("COMMIT 失败：\(lastErrorMessage())")
                }
                return true
            } catch {
                sqliteLogger.error("saveExamAnswers 失败，已回滚：\(error.localizedDescription, privacy: .public)")
                exec("ROLLBACK;")
                return false
            }
        }
    }

    private enum SQLiteError: LocalizedError {
        case statementFailed(String)

        var errorDescription: String? {
            switch self {
            case .statementFailed(let message): return message
            }
        }
    }

    /// 执行一条不返回数据的语句，失败时抛出。
    private func execChecked(_ sql: String) throws {
        guard exec(sql) else {
            throw SQLiteError.statementFailed("SQL 执行失败：\(lastErrorMessage())")
        }
    }

    /// prepare + 自动 finalize；闭包内任一步失败都会向上抛出，避免半提交。
    private func run(_ sql: String, _ body: (OpaquePointer) throws -> Void) throws {
        guard let stmt = prepare(sql) else {
            throw SQLiteError.statementFailed("SQL 预编译失败：\(lastErrorMessage())")
        }
        defer { sqlite3_finalize(stmt) }
        try body(stmt)
    }

    private func step(_ stmt: OpaquePointer) throws {
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw SQLiteError.statementFailed("写入失败：\(lastErrorMessage())")
        }
    }

    private func lastErrorMessage() -> String {
        guard let db else { return "数据库未打开" }
        return String(cString: sqlite3_errmsg(db))
    }

    private func encodeJSONStrict<T: Encodable>(_ value: T) throws -> String {
        guard let text = encodeJSON(value) else {
            throw SQLiteError.statementFailed("JSON 编码失败（\(T.self)）")
        }
        return text
    }

    // MARK: - Low-level helpers

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        guard let db else { return false }
        var error: UnsafeMutablePointer<CChar>?
        let code = sqlite3_exec(db, sql, nil, nil, &error)
        if code != SQLITE_OK {
            if let error {
                sqliteLogger.error("exec 失败：\(String(cString: error), privacy: .public)")
                sqlite3_free(error)
            }
            return false
        }
        return true
    }

    private func prepare(_ sql: String) -> OpaquePointer? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
            sqliteLogger.error("prepare 失败：\(String(cString: sqlite3_errmsg(db)), privacy: .public)")
            return nil
        }
        return stmt
    }

    private func singleText(_ sql: String) -> String? {
        guard let stmt = prepare(sql) else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return columnText(stmt, 0)
    }

    private func metaValue(_ key: String) -> String? {
        guard let stmt = prepare("SELECT value FROM meta WHERE key = ?") else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, key)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return columnText(stmt, 0)
    }

    private func setMetaChecked(_ key: String, _ value: String) throws {
        try run("INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)") { stmt in
            bindText(stmt, 1, key)
            bindText(stmt, 2, value)
            try step(stmt)
        }
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        guard let stmt else { return }
        if let value {
            _ = value.withCString { sqlite3_bind_text(stmt, index, $0, -1, SQLITE_TRANSIENT) }
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindInt(_ stmt: OpaquePointer?, _ index: Int32, _ value: Int) {
        sqlite3_bind_int64(stmt, index, Int64(value))
    }

    private func bindOptionalInt(_ stmt: OpaquePointer?, _ index: Int32, _ value: Int?) {
        if let value {
            sqlite3_bind_int64(stmt, index, Int64(value))
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindDate(_ stmt: OpaquePointer?, _ index: Int32, _ value: Date?) {
        if let value {
            sqlite3_bind_double(stmt, index, value.timeIntervalSince1970)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard let stmt, sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cString = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cString)
    }

    private func columnInt(_ stmt: OpaquePointer?, _ index: Int32) -> Int {
        Int(sqlite3_column_int64(stmt, index))
    }

    private func columnOptionalInt(_ stmt: OpaquePointer?, _ index: Int32) -> Int? {
        guard let stmt, sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int64(stmt, index))
    }

    private func columnDate(_ stmt: OpaquePointer?, _ index: Int32) -> Date? {
        guard let stmt, sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(stmt, index))
    }

    private func encodeJSON<T: Encodable>(_ value: T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from text: String?) -> T? {
        guard let text, let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
