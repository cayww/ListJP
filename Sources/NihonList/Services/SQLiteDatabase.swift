import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// 基于 SQLite 的持久化层：保存学习数据（settings / 单词状态 / 计划 / 打卡 / 语法状态等）
/// 与 AI 释义缓存。每个表的主键用业务 ID，所有写入在同一事务内完成；
/// 各方法通过内部串行队列串行化，可从任意线程调用。
final class SQLiteDatabase {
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
        CREATE TABLE IF NOT EXISTS custom_words (
            id TEXT PRIMARY KEY,
            w TEXT NOT NULL,
            k TEXT NOT NULL,
            m TEXT NOT NULL,
            added_at REAL NOT NULL,
            sort_order INTEGER NOT NULL DEFAULT 0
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

            if let stmt = prepare("SELECT id, w, k, m, added_at FROM custom_words ORDER BY sort_order ASC") {
                var words: [CustomWord] = []
                while sqlite3_step(stmt) == SQLITE_ROW {
                    words.append(CustomWord(
                        id: columnText(stmt, 0) ?? "",
                        w: columnText(stmt, 1) ?? "",
                        k: columnText(stmt, 2) ?? "",
                        m: columnText(stmt, 3) ?? "",
                        addedAt: columnDate(stmt, 4) ?? Date()
                    ))
                }
                sqlite3_finalize(stmt)
                state.customWords = words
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

            return state
        }
    }

    /// 将完整状态写入 SQLite（单事务全量替换）。状态中各集合本身是稀疏的，写入量很小。
    func saveState(_ state: PersistedState) {
        queue.sync {
            guard db != nil else { return }
            exec("BEGIN IMMEDIATE TRANSACTION;")

            if let stmt = prepare("INSERT OR REPLACE INTO settings (id, json) VALUES (1, ?)") {
                bindText(stmt, 1, encodeJSON(state.settings) ?? "{}")
                sqlite3_step(stmt)
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM meta;")
            setMeta("schema_version", "1")
            if let raw = state.lastLevelRaw { setMeta("last_level_raw", raw) }
            if let raw = state.grammarLastKeyRaw { setMeta("grammar_last_key_raw", raw) }

            exec("DELETE FROM word_states;")
            if let stmt = prepare("INSERT INTO word_states (word_id, hardness, starred_at, meaning_override) VALUES (?, ?, ?, ?)") {
                for (id, ws) in state.wordStates {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, id)
                    bindInt(stmt, 2, ws.hardness)
                    bindDate(stmt, 3, ws.starredAt)
                    bindText(stmt, 4, ws.meaningOverride)
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM custom_words;")
            if let stmt = prepare("INSERT INTO custom_words (id, w, k, m, added_at, sort_order) VALUES (?, ?, ?, ?, ?, ?)") {
                for (index, word) in state.customWords.enumerated() {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, word.id)
                    bindText(stmt, 2, word.w)
                    bindText(stmt, 3, word.k)
                    bindText(stmt, 4, word.m)
                    bindDate(stmt, 5, word.addedAt)
                    bindInt(stmt, 6, index)
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM plans;")
            if let stmt = prepare("INSERT INTO plans (plan_key, current_day, json) VALUES (?, ?, ?)") {
                for (key, plan) in state.plans {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, key)
                    bindInt(stmt, 2, plan.currentDay)
                    bindText(stmt, 3, encodeJSON(plan) ?? "{}")
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM grammar_states;")
            if let stmt = prepare("INSERT INTO grammar_states (point_id, mastered, starred, hardness) VALUES (?, ?, ?, ?)"),
               let grammarStates = state.grammarStates {
                for (id, gs) in grammarStates {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, id)
                    bindInt(stmt, 2, gs.mastered ? 1 : 0)
                    bindInt(stmt, 3, gs.starred ? 1 : 0)
                    bindOptionalInt(stmt, 4, gs.hardness)
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM grammar_plans;")
            if let stmt = prepare("INSERT INTO grammar_plans (plan_key, current_day, json) VALUES (?, ?, ?)"),
               let grammarPlans = state.grammarPlans {
                for (key, plan) in grammarPlans {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, key)
                    bindInt(stmt, 2, plan.currentDay)
                    bindText(stmt, 3, encodeJSON(plan) ?? "{}")
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM study_log;")
            if let stmt = prepare("INSERT INTO study_log (day_key, json) VALUES (?, ?)") {
                for (key, record) in state.studyLog {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, key)
                    bindText(stmt, 2, encodeJSON(record) ?? "{}")
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM ai_explanations;")
            if let stmt = prepare("INSERT OR REPLACE INTO ai_explanations (kind, item_id, content, provider, model, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)"),
               let explanations = state.aiExplanations {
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
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM wrong_book;")
            if let stmt = prepare("INSERT INTO wrong_book (id, json, sort_order) VALUES (?, ?, ?)"),
               let entries = state.wrongBook {
                for (index, entry) in entries.enumerated() {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, entry.id)
                    bindText(stmt, 2, encodeJSON(entry) ?? "{}")
                    bindInt(stmt, 3, index)
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM notes;")
            if let stmt = prepare("INSERT OR REPLACE INTO notes (note_key, json) VALUES (?, ?)"),
               let notes = state.notes {
                for (key, note) in notes {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, key)
                    bindText(stmt, 2, encodeJSON(note) ?? "{}")
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("DELETE FROM sentence_analyses;")
            if let stmt = prepare("INSERT OR REPLACE INTO sentence_analyses (sentence, json, updated_at) VALUES (?, ?, ?)"),
               let records = state.sentenceAnalyses {
                for record in records.values {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    bindText(stmt, 1, record.sentence)
                    bindText(stmt, 2, encodeJSON(record) ?? "{}")
                    bindDate(stmt, 3, record.updatedAt)
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }

            exec("COMMIT;")
        }
    }

    // MARK: - Low-level helpers

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        guard let db else { return false }
        var error: UnsafeMutablePointer<CChar>?
        let code = sqlite3_exec(db, sql, nil, nil, &error)
        if code != SQLITE_OK {
            if let error {
                print("[SQLite] exec failed: \(String(cString: error))")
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
            print("[SQLite] prepare failed: \(String(cString: sqlite3_errmsg(db)))")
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

    private func setMeta(_ key: String, _ value: String) {
        guard let stmt = prepare("INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)") else { return }
        bindText(stmt, 1, key)
        bindText(stmt, 2, value)
        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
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
