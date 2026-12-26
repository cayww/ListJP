import Foundation
import SwiftUI
import UIKit

/// iCloud Drive 文件夹同步服务：每台设备独立目录 + 领域文件 + 逻辑版本号 + 条目/字段 LWW。
@MainActor
final class SyncService: ObservableObject {
    static let shared = SyncService()

    @Published private(set) var enabled: Bool
    @Published private(set) var connected = false
    @Published private(set) var folderName: String = ""
    @Published private(set) var isSyncing = false
    @Published private(set) var isWaitingForUpload = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var lastOutcome: String?
    @Published private(set) var errorMessage: String?

    /// 本地改动停止多久后自动上传；前台定期拉取间隔。
    private let localChangeDebounceNanos: UInt64 = 15_000_000_000
    private let periodicRefreshNanos: UInt64 = 120_000_000_000

    private enum Keys {
        static let enabled = "sync.enabled"
        static let bookmark = "sync.folderBookmark"
        static let lastSyncedAt = "sync.lastSyncedAt"
        static let lastOutcome = "sync.lastOutcome"
    }

    private let defaults = UserDefaults.standard
    private var folderURL: URL?
    private var accessingSecurityScope = false
    private var connectionGeneration = 0
    private var provideState: (() -> PersistedState)?
    private var applyState: ((PersistedState) -> Void)?
    private var debounceTask: Task<Void, Never>?
    private var periodicTask: Task<Void, Never>?
    private var uploadCheckTask: Task<Void, Never>?
    private var uploadCheckToken: UUID?
    private var uploadBackgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var pendingSync = false
    private var lastOutcomeBase: String?
    private var lastHadPendingDownloads = false
    private lazy var deviceID: UUID = KeychainStore.syncDeviceID()

    private var deviceName: String {
        UIDevice.current.name
    }

    private init() {
        enabled = defaults.bool(forKey: Keys.enabled)
        lastSyncedAt = defaults.object(forKey: Keys.lastSyncedAt) as? Date
        lastOutcome = defaults.string(forKey: Keys.lastOutcome)
    }

    func attach(provideState: @escaping () -> PersistedState, applyState: @escaping (PersistedState) -> Void) {
        self.provideState = provideState
        self.applyState = applyState
    }

    var hasSavedBookmark: Bool {
        defaults.data(forKey: Keys.bookmark) != nil
    }

    // MARK: - Connection lifecycle

    func start() {
        guard enabled else { return }
        if hasSavedBookmark {
            if restoreConnection() {
                startPeriodicRefresh()
                triggerImmediateSync()
            }
        } else {
            errorMessage = "请选择 iCloud Drive 同步文件夹。"
        }
    }

    /// 开关打开时调用：能从已保存授权恢复则直接连接，并返回是否已连接。
    @discardableResult
    func enableFromSavedFolder() -> Bool {
        guard hasSavedBookmark else { return false }
        guard restoreConnection() else { return false }
        enabled = true
        defaults.set(true, forKey: Keys.enabled)
        startPeriodicRefresh()
        triggerImmediateSync()
        return true
    }

    /// 用户通过文件夹选择器选定一个文件夹。
    func connect(to url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        let folder = url.standardizedFileURL
        if let message = validateSyncFolder(folder) {
            if scoped { url.stopAccessingSecurityScopedResource() }
            errorMessage = message
            if !connected {
                enabled = false
                defaults.set(false, forKey: Keys.enabled)
                folderName = ""
            }
            return
        }
        let bookmarkData: Data
        do {
            bookmarkData = try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            errorMessage = "无法保存文件夹授权：\(error.localizedDescription)"
            if !connected {
                enabled = false
                defaults.set(false, forKey: Keys.enabled)
            }
            return
        }
        releaseConnection()
        defaults.set(bookmarkData, forKey: Keys.bookmark)
        accessingSecurityScope = scoped
        folderURL = folder
        folderName = folder.lastPathComponent
        connected = true
        enabled = true
        defaults.set(true, forKey: Keys.enabled)
        errorMessage = nil
        startPeriodicRefresh()
        triggerImmediateSync()
    }

    func reportPickerFailure(_ error: Error) {
        let ns = error as NSError
        if ns.code == NSUserCancelledError { return }
        errorMessage = "无法访问所选文件夹：\(error.localizedDescription)"
    }

    func disable() {
        enabled = false
        defaults.set(false, forKey: Keys.enabled)
        releaseConnection()
        errorMessage = nil
    }

    /// 关闭同步并清除保存的文件夹授权，之后重新开启需要重新选择文件夹。
    func forgetFolder() {
        enabled = false
        defaults.set(false, forKey: Keys.enabled)
        defaults.removeObject(forKey: Keys.bookmark)
        releaseConnection()
        folderName = ""
        lastOutcome = nil
        defaults.removeObject(forKey: Keys.lastOutcome)
        errorMessage = nil
    }

    /// 校验所选文件夹：必须存在、是目录、可写，且位于 iCloud Drive 中。
    private func validateSyncFolder(_ url: URL) -> String? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return "所选位置不是有效文件夹，请重新选择。"
        }
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemContainerDisplayNameKey, .isWritableKey])
        let path = url.standardizedFileURL.path
        let providerName = values?.ubiquitousItemContainerDisplayName ?? ""
        let isICloudDrive = path.contains("com~apple~CloudDocs")
            || path.contains("/Mobile Documents/")
            || providerName.localizedCaseInsensitiveContains("iCloud Drive")
            || values?.isUbiquitousItem == true
        guard isICloudDrive else {
            return "请选择 iCloud Drive 中的文件夹（当前所选位置不是 iCloud Drive）。"
        }
        let writable = values?.isWritable ?? FileManager.default.isWritableFile(atPath: url.path)
        guard writable else {
            return "该文件夹不可写，请选择其他 iCloud Drive 文件夹。"
        }
        return nil
    }

    @discardableResult
    private func restoreConnection() -> Bool {
        guard let data = defaults.data(forKey: Keys.bookmark) else { return false }
        do {
            var stale = false
            let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            let scoped = url.startAccessingSecurityScopedResource()
            if let message = validateSyncFolder(url) {
                if scoped { url.stopAccessingSecurityScopedResource() }
                markUnavailable(message: message, keepScope: false)
                return false
            }
            if stale {
                if let newBookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                    defaults.set(newBookmark, forKey: Keys.bookmark)
                }
            }
            connectionGeneration += 1
            accessingSecurityScope = scoped
            folderURL = url
            folderName = url.lastPathComponent
            connected = true
            errorMessage = nil
            return true
        } catch {
            connected = false
            errorMessage = "无法恢复同步文件夹：\(error.localizedDescription)"
            return false
        }
    }

    private func releaseConnection() {
        connectionGeneration += 1
        debounceTask?.cancel(); debounceTask = nil
        periodicTask?.cancel(); periodicTask = nil
        uploadCheckTask?.cancel(); uploadCheckTask = nil
        uploadCheckToken = nil
        endUploadBackgroundTask()
        isWaitingForUpload = false
        if accessingSecurityScope, let folderURL {
            folderURL.stopAccessingSecurityScopedResource()
        }
        accessingSecurityScope = false
        folderURL = nil
        connected = false
        isSyncing = false
        pendingSync = false
    }

    private func markUnavailable(message: String, keepScope: Bool) {
        if !keepScope, accessingSecurityScope, let folderURL {
            folderURL.stopAccessingSecurityScopedResource()
        }
        if !keepScope {
            accessingSecurityScope = false
            folderURL = nil
        }
        periodicTask?.cancel(); periodicTask = nil
        connected = false
        errorMessage = message
    }

    // MARK: - Lifecycle

    func handleForeground() {
        guard enabled else { return }
        if !connected {
            guard restoreConnection() else { return }
        }
        startPeriodicRefresh()
        triggerImmediateSync()
    }

    func handleBackground() {
        periodicTask?.cancel(); periodicTask = nil
        guard enabled, connected else { return }
        debounceTask?.cancel(); debounceTask = nil
        Task { await self.performSync() }
    }

    private func startPeriodicRefresh() {
        periodicTask?.cancel()
        let interval = periodicRefreshNanos
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: interval)
                guard let self, !Task.isCancelled else { return }
                if self.enabled, self.connected {
                    await self.performSync()
                } else if !self.enabled {
                    return
                }
            }
        }
    }

    // MARK: - Sync scheduling

    /// 本地数据变化后延迟推送：持续学习期间反复改动会不断重置计时，停顿后再合并上传一次。
    func scheduleSync() {
        guard enabled, connected else { return }
        debounceTask?.cancel()
        let delay = localChangeDebounceNanos
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            await self?.performSync()
        }
    }

    /// 连接、回到前台等场景立即同步一次（不经过本地改动防抖）。
    private func triggerImmediateSync() {
        guard enabled, connected else { return }
        debounceTask?.cancel(); debounceTask = nil
        Task { await self.performSync() }
    }

    /// 设置页「立即同步」。
    func syncNow() {
        guard enabled else { return }
        if !connected {
            guard restoreConnection() else { return }
        }
        startPeriodicRefresh()
        triggerImmediateSync()
    }

    // MARK: - Sync

    private func performSync() async {
        guard enabled, connected, let folder = folderURL else { return }
        if isSyncing {
            pendingSync = true
            return
        }
        isSyncing = true
        // 用户可能同步中途切走 App：先申请后台时间完成写入与 iCloud 上传。
        beginUploadBackgroundTask()
        let gen = connectionGeneration

        do {
            let deviceID = self.deviceID
            let raw = try await Task.detached(priority: .utility) {
                (
                    try await SyncFileStore.readAllDomainFiles(in: folder, excludingDeviceID: deviceID),
                    SyncFileStore.loadKnownMeta()
                )
            }.value
            guard gen == connectionGeneration, enabled, connected else {
                finishSyncAttempt()
                return
            }
            guard let provideState else {
                finishSyncAttempt()
                return
            }
            // PersistedState 只在主线程读取一次快照；解码、逐条 SHA256 合并、生成待写入数据
            // 全部放到后台，避免上万条词状态合并卡住主线程。
            let local = provideState()
            let localExamAnswers = ExamProgressStore.shared.answers
            let localExamSessions = ExamSessionStore.shared.sessions
            let deviceName = self.deviceName
            let rawFiles = raw.0.files
            let hasPendingDownloads = raw.0.hasPendingDownloads
            let knownMeta = raw.1
            let computation = try await Task.detached(priority: .utility) {
                try Self.computeSync(
                    local: local,
                    localExamAnswers: localExamAnswers,
                    localExamSessions: localExamSessions,
                    rawFiles: rawFiles,
                    knownMeta: knownMeta,
                    deviceID: deviceID,
                    deviceName: deviceName
                )
            }.value
            guard gen == connectionGeneration, enabled, connected else {
                finishSyncAttempt()
                return
            }

            if !computation.writes.isEmpty {
                let writes = computation.writes
                try await Task.detached(priority: .utility) {
                    for (domain, data) in writes {
                        try SyncFileStore.writeDomainData(data, domain: domain, in: folder, deviceID: deviceID)
                    }
                }.value
                guard gen == connectionGeneration, enabled, connected else {
                    finishSyncAttempt()
                    return
                }
            }

            // 写入本地文件不等于已传上 iCloud：文件 App 中仍可能显示上传中，等待并跟踪上传完成。
            let uploadTimeout: TimeInterval = computation.writes.isEmpty ? 0 : 5
            let uploadsPending = await Task.detached(priority: .utility) {
                let uploaded = await SyncFileStore.waitForUploads(in: folder, deviceID: deviceID, timeout: uploadTimeout)
                return !uploaded
            }.value
            guard gen == connectionGeneration, enabled, connected else {
                finishSyncAttempt()
                return
            }

            // 后台合并期间用户可能继续编辑：有更新时保留本机更改，立即补跑一轮同步再合并。
            let currentState = provideState()
            let stateChangedDuringSync = currentState != local
            let examAnswersChangedDuringSync = ExamProgressStore.shared.answers != localExamAnswers
            let examSessionsChangedDuringSync = ExamSessionStore.shared.sessions != localExamSessions
            if stateChangedDuringSync || examAnswersChangedDuringSync || examSessionsChangedDuringSync {
                pendingSync = true
            }
            if !stateChangedDuringSync, computation.newState != local {
                applyState?(computation.newState)
            }
            if !examAnswersChangedDuringSync, computation.newExamAnswers != localExamAnswers {
                ExamProgressStore.shared.replaceAll(computation.newExamAnswers)
            }
            if !examSessionsChangedDuringSync, computation.newExamSessions != localExamSessions {
                ExamSessionStore.shared.applySynced(computation.newExamSessions)
            }

            // 本机在合并期间又有改动时，本次合并结果没有应用到本机；known 也必须保持旧值，
            // 否则下一轮会把「尚未合并进来的远端条目」误判成本机删除并发布墓碑。
            if !stateChangedDuringSync, !examAnswersChangedDuringSync, !examSessionsChangedDuringSync {
                // applySynced 只把考试会话写入提交到后台串行队列；knownMeta 必须等快照文件真正落盘后再写，
                // 否则崩溃/写盘失败后下次启动会把磁盘上的旧快照误判为本机增删，进而发布错误的墓碑或复活数据。
                if computation.newExamSessions != localExamSessions {
                    ExamSessionStore.shared.flushSynchronously()
                }
                let knownToSave = computation.known
                try await Task.detached(priority: .utility) {
                    try SyncFileStore.saveKnownMeta(knownToSave)
                }.value
            }
            guard gen == connectionGeneration, enabled, connected else {
                finishSyncAttempt()
                return
            }

            errorMessage = nil
            let now = Date()
            lastSyncedAt = now
            defaults.set(now, forKey: Keys.lastSyncedAt)
            lastOutcomeBase = computation.outcome
            lastHadPendingDownloads = hasPendingDownloads
            isWaitingForUpload = uploadsPending
            applyOutcome()
            if hasPendingDownloads {
                schedulePendingDownloadRetry()
            }
            if uploadsPending {
                scheduleUploadRetry()
            }
        } catch {
            guard gen == connectionGeneration else {
                finishSyncAttempt()
                return
            }
            handleSyncError(error)
        }

        finishSyncAttempt()
    }

    private func applyOutcome() {
        let base = lastOutcomeBase ?? "已同步"
        var outcome: String
        if isWaitingForUpload {
            outcome = base == "已同步" ? "等待 iCloud 上传" : "已保存到同步文件夹 · 等待 iCloud 上传"
        } else {
            outcome = base
        }
        if lastHadPendingDownloads {
            outcome += outcome.isEmpty ? "其他设备文件仍在下载" : " · 其他设备文件仍在下载"
        }
        lastOutcome = outcome
        defaults.set(outcome, forKey: Keys.lastOutcome)
    }

    /// 领域文件仍在上传时持续检查；离开 App 时申请一段后台时间让上传完成。
    private func scheduleUploadRetry() {
        guard uploadCheckTask == nil else { return }
        let token = UUID()
        uploadCheckToken = token
        beginUploadBackgroundTask()
        uploadCheckTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self, !Task.isCancelled, self.uploadCheckToken == token else { return }
                guard self.enabled, self.connected, let folder = self.folderURL else { break }
                let deviceID = self.deviceID
                let uploaded = await Task.detached(priority: .utility) {
                    await SyncFileStore.waitForUploads(in: folder, deviceID: deviceID, timeout: 0)
                }.value
                guard !Task.isCancelled, self.uploadCheckToken == token else { return }
                if uploaded {
                    self.isWaitingForUpload = false
                    self.applyOutcome()
                    break
                }
            }
            self?.finishUploadCheck(token: token)
        }
    }

    private func finishUploadCheck(token: UUID) {
        guard uploadCheckToken == token else { return }
        uploadCheckTask = nil
        uploadCheckToken = nil
        endUploadBackgroundTask()
    }

    private func beginUploadBackgroundTask() {
        guard uploadBackgroundTask == .invalid else { return }
        uploadBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "NihonListSync") { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.uploadCheckTask?.cancel()
                self.uploadCheckTask = nil
                self.uploadCheckToken = nil
                self.endUploadBackgroundTask()
            }
        }
    }

    private func endUploadBackgroundTask() {
        guard uploadBackgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(uploadBackgroundTask)
        uploadBackgroundTask = .invalid
    }

    /// 其他设备仍有文件未从 iCloud 下载完成时，稍后自动补跑一轮，避免停留在旧的「已同步」状态。
    private func schedulePendingDownloadRetry() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.performSync()
        }
    }

    /// 一次同步尝试结束：释放 isSyncing；期间累积的改动请求立即补跑一次，不再等下一个防抖/轮询周期。
    private func finishSyncAttempt() {
        isSyncing = false
        if uploadCheckTask == nil {
            endUploadBackgroundTask()
        }
        if pendingSync {
            pendingSync = false
            Task { await self.performSync() }
        }
    }

    /// 纯计算阶段（后台线程）：解码各设备领域文件 → 条目/字段 LWW 合并 → 生成待发布的领域文件与新的 known 元数据。
    /// 只使用传入的快照，不触碰主线程状态。
    private struct SyncComputation {
        let newState: PersistedState
        let newExamAnswers: [String: [String: Int]]
        let newExamSessions: [String: ExamSessionSnapshot]
        let writes: [(SyncDomain, Data)]
        let known: SyncKnownMeta
        let outcome: String
    }

    nonisolated private static func computeSync(
        local: PersistedState,
        localExamAnswers: [String: [String: Int]],
        localExamSessions: [String: ExamSessionSnapshot],
        rawFiles: [SyncDomain: [Data]],
        knownMeta: SyncKnownMeta,
        deviceID: UUID,
        deviceName: String
    ) throws -> SyncComputation {
        let clock = SyncRevisionClock(defaults: .standard, deviceID: deviceID, deviceName: deviceName)
        defer { clock.persistCounter() }

        func decodeMap<T: Codable & Equatable>(_ domain: SyncDomain, _ type: T.Type) throws -> [SyncRecord<SyncedMap<T>>] {
            guard let dataList = rawFiles[domain] else { return [] }
            var records: [SyncRecord<SyncedMap<T>>] = []
            for data in dataList {
                do {
                    records.append(try JSONDecoder().decode(SyncRecord<SyncedMap<T>>.self, from: data))
                } catch {
                    throw SyncFileError.corrupt("同步文件格式异常，无法读取。")
                }
            }
            return records
        }

        let state = local
        let prefRecords = try decodeMap(.preferences, JSONValue.self)
        let wordRecords = try decodeMap(.wordStates, WordState.self)
        let grammarRecords = try decodeMap(.grammarStates, GrammarState.self)
        let wordPlanRecords = try decodeMap(.wordPlans, PlanProgress.self)
        let grammarPlanRecords = try decodeMap(.grammarPlans, GrammarPlanProgress.self)
        let studyRecords = try decodeMap(.studyLog, StudyDayRecord.self)
        let aiRecords = try decodeMap(.aiExplanations, AIExplanation.self)
        let wrongBookRecords = try decodeMap(.wrongBook, WrongBookEntry.self)
        let notesRecords = try decodeMap(.notes, UserNote.self)
        let sentenceRecords = try decodeMap(.sentenceAnalyses, SentenceAnalysisRecord.self)
        let examRecordRecords = try decodeMap(.examRecords, ExamRecord.self)
        let studySessionRecords = try decodeMap(.studySessions, StudySession.self)
        let quizBucketRecords = try decodeMap(.quizBuckets, QuizBucket.self)
        let examAnswerRecords = try decodeMap(.examAnswers, SyncedExamAnswer.self)
        let examSessionRecords = try decodeMap(.examSessions, ExamSessionMeta.self)
        let examSessionAnswerRecords = try decodeMap(.examSessionAnswers, SyncedExamAnswer.self)
        let metaRecords = try decodeMap(.meta, String.self)

        func hasEntries<T: Codable & Equatable>(_ records: [SyncRecord<SyncedMap<T>>]) -> Bool {
            records.contains { !($0.payload?.entries.isEmpty ?? true) }
        }
        let hadRemoteEntries = hasEntries(prefRecords) || hasEntries(wordRecords) || hasEntries(grammarRecords)
            || hasEntries(wordPlanRecords) || hasEntries(grammarPlanRecords) || hasEntries(studyRecords)
            || hasEntries(aiRecords) || hasEntries(wrongBookRecords) || hasEntries(notesRecords)
            || hasEntries(sentenceRecords) || hasEntries(examRecordRecords) || hasEntries(studySessionRecords)
            || hasEntries(quizBucketRecords) || hasEntries(examAnswerRecords)
            || hasEntries(examSessionRecords) || hasEntries(examSessionAnswerRecords) || hasEntries(metaRecords)

        let pref = try SyncMergeEngine.mergePreferences(local: state.settings, known: knownMeta.preferences, records: prefRecords, clock: clock)
        let words = try SyncMergeEngine.mergeCollection(domain: .wordStates, localItems: state.wordStates, known: knownMeta.known(for: .wordStates), records: wordRecords, clock: clock)
        let grammar = try SyncMergeEngine.mergeCollection(domain: .grammarStates, localItems: state.grammarStates ?? [:], known: knownMeta.known(for: .grammarStates), records: grammarRecords, clock: clock)
        let wordPlans = try SyncMergeEngine.mergeCollection(domain: .wordPlans, localItems: state.plans, known: knownMeta.known(for: .wordPlans), records: wordPlanRecords, clock: clock)
        let grammarPlans = try SyncMergeEngine.mergeCollection(domain: .grammarPlans, localItems: state.grammarPlans ?? [:], known: knownMeta.known(for: .grammarPlans), records: grammarPlanRecords, clock: clock)
        let study = try SyncMergeEngine.mergeCollection(domain: .studyLog, localItems: state.studyLog, known: knownMeta.known(for: .studyLog), records: studyRecords, clock: clock)
        let ai = try SyncMergeEngine.mergeCollection(domain: .aiExplanations, localItems: state.aiExplanations ?? [:], known: knownMeta.known(for: .aiExplanations), records: aiRecords, clock: clock)
        let wrongBook = try SyncMergeEngine.mergeCollection(
            domain: .wrongBook,
            localItems: Dictionary((state.wrongBook ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
            known: knownMeta.known(for: .wrongBook),
            records: wrongBookRecords,
            clock: clock
        )
        let notes = try SyncMergeEngine.mergeCollection(domain: .notes, localItems: state.notes ?? [:], known: knownMeta.known(for: .notes), records: notesRecords, clock: clock)
        let sentences = try SyncMergeEngine.mergeCollection(domain: .sentenceAnalyses, localItems: state.sentenceAnalyses ?? [:], known: knownMeta.known(for: .sentenceAnalyses), records: sentenceRecords, clock: clock)
        let examRecords = try SyncMergeEngine.mergeCollection(
            domain: .examRecords,
            localItems: Dictionary((state.examRecords ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
            known: knownMeta.known(for: .examRecords),
            records: examRecordRecords,
            clock: clock
        )
        let studySessions = try SyncMergeEngine.mergeCollection(
            domain: .studySessions,
            localItems: Dictionary((state.studySessions ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
            known: knownMeta.known(for: .studySessions),
            records: studySessionRecords,
            clock: clock
        )
        let quizBuckets = try SyncMergeEngine.mergeCollection(domain: .quizBuckets, localItems: state.quizBuckets ?? [:], known: knownMeta.known(for: .quizBuckets), records: quizBucketRecords, clock: clock)
        var localExamAnswerItems: [String: SyncedExamAnswer] = [:]
        for (examID, questionMap) in localExamAnswers {
            for (questionID, option) in questionMap {
                let item = SyncedExamAnswer(examID: examID, questionID: questionID, option: option)
                localExamAnswerItems[item.key] = item
            }
        }
        let examAnswers = try SyncMergeEngine.mergeCollection(
            domain: .examAnswers,
            localItems: localExamAnswerItems,
            known: knownMeta.known(for: .examAnswers),
            records: examAnswerRecords,
            clock: clock
        )
        var localExamSessionItems: [String: ExamSessionMeta] = [:]
        var localExamSessionAnswerItems: [String: SyncedExamAnswer] = [:]
        for (examID, snapshot) in localExamSessions {
            localExamSessionItems[examID] = snapshot.meta
            for (questionID, option) in snapshot.answers {
                let item = SyncedExamAnswer(examID: examID, questionID: questionID, option: option)
                localExamSessionAnswerItems[item.key] = item
            }
        }
        let examSessions = try SyncMergeEngine.mergeCollection(
            domain: .examSessions,
            localItems: localExamSessionItems,
            known: knownMeta.known(for: .examSessions),
            records: examSessionRecords,
            clock: clock
        )
        let examSessionAnswers = try SyncMergeEngine.mergeCollection(
            domain: .examSessionAnswers,
            localItems: localExamSessionAnswerItems,
            known: knownMeta.known(for: .examSessionAnswers),
            records: examSessionAnswerRecords,
            clock: clock
        )
        var localMetaItems: [String: String] = [:]
        if let v = state.lastLevelRaw { localMetaItems["lastLevelRaw"] = v }
        if let v = state.grammarLastKeyRaw { localMetaItems["grammarLastKeyRaw"] = v }
        let meta = try SyncMergeEngine.mergeCollection(domain: .meta, localItems: localMetaItems, known: knownMeta.known(for: .meta), records: metaRecords, clock: clock)

        var newState = state
        newState.settings = pref.settings
        newState.wordStates = words.items
        newState.grammarStates = grammar.items
        newState.plans = wordPlans.items
        newState.grammarPlans = grammarPlans.items
        newState.studyLog = study.items
        newState.aiExplanations = ai.items
        newState.wrongBook = wrongBook.items.values.sorted { $0.addedAt > $1.addedAt }
        newState.notes = notes.items.isEmpty ? nil : notes.items
        newState.sentenceAnalyses = sentences.items.isEmpty ? nil : sentences.items
        newState.examRecords = examRecords.items.isEmpty ? nil : examRecords.items.values.sorted { $0.finishedAt > $1.finishedAt }
        newState.studySessions = studySessions.items.isEmpty ? nil : studySessions.items.values.sorted { $0.startedAt < $1.startedAt }
        newState.quizBuckets = quizBuckets.items.isEmpty ? nil : quizBuckets.items
        newState.lastLevelRaw = meta.items["lastLevelRaw"]
        newState.grammarLastKeyRaw = meta.items["grammarLastKeyRaw"]
        var newExamAnswers: [String: [String: Int]] = [:]
        for item in examAnswers.items.values {
            newExamAnswers[item.examID, default: [:]][item.questionID] = item.option
        }
        var sessionAnswersByExam: [String: [String: Int]] = [:]
        for item in examSessionAnswers.items.values {
            sessionAnswersByExam[item.examID, default: [:]][item.questionID] = item.option
        }
        var newExamSessions: [String: ExamSessionSnapshot] = [:]
        for (examID, sessionMeta) in examSessions.items {
            newExamSessions[examID] = ExamSessionSnapshot(meta: sessionMeta, answers: sessionAnswersByExam[examID] ?? [:])
        }

        let anyLocalEdits = pref.localEdits || words.localEdits || grammar.localEdits || wordPlans.localEdits
            || grammarPlans.localEdits || study.localEdits
            || ai.localEdits || wrongBook.localEdits || notes.localEdits || sentences.localEdits
            || examRecords.localEdits || studySessions.localEdits || quizBuckets.localEdits
            || examAnswers.localEdits || examSessions.localEdits || examSessionAnswers.localEdits
            || meta.localEdits
        let anyApplied = newState != local
            || newExamAnswers != localExamAnswers
            || newExamSessions != localExamSessions

        var writes: [(SyncDomain, Data)] = []
        func appendWrite<T: Codable>(_ domain: SyncDomain, _ payload: SyncedMap<T>, _ needsPublish: Bool) throws {
            guard needsPublish, !payload.entries.isEmpty else { return }
            let record = try clock.makeRecord(payload)
            writes.append((domain, try JSONEncoder().encode(record)))
        }
        try appendWrite(.preferences, pref.payload, pref.needsPublish)
        try appendWrite(.wordStates, words.payload, words.needsPublish)
        try appendWrite(.grammarStates, grammar.payload, grammar.needsPublish)
        try appendWrite(.wordPlans, wordPlans.payload, wordPlans.needsPublish)
        try appendWrite(.grammarPlans, grammarPlans.payload, grammarPlans.needsPublish)
        try appendWrite(.studyLog, study.payload, study.needsPublish)
        try appendWrite(.aiExplanations, ai.payload, ai.needsPublish)
        try appendWrite(.wrongBook, wrongBook.payload, wrongBook.needsPublish)
        try appendWrite(.notes, notes.payload, notes.needsPublish)
        try appendWrite(.sentenceAnalyses, sentences.payload, sentences.needsPublish)
        try appendWrite(.examRecords, examRecords.payload, examRecords.needsPublish)
        try appendWrite(.studySessions, studySessions.payload, studySessions.needsPublish)
        try appendWrite(.quizBuckets, quizBuckets.payload, quizBuckets.needsPublish)
        try appendWrite(.examAnswers, examAnswers.payload, examAnswers.needsPublish)
        try appendWrite(.examSessions, examSessions.payload, examSessions.needsPublish)
        try appendWrite(.examSessionAnswers, examSessionAnswers.payload, examSessionAnswers.needsPublish)
        try appendWrite(.meta, meta.payload, meta.needsPublish)

        var newKnown = knownMeta
        newKnown.preferences = pref.known
        newKnown.setKnown(words.known, for: .wordStates)
        newKnown.setKnown(grammar.known, for: .grammarStates)
        newKnown.setKnown(wordPlans.known, for: .wordPlans)
        newKnown.setKnown(grammarPlans.known, for: .grammarPlans)
        newKnown.setKnown(study.known, for: .studyLog)
        newKnown.setKnown(ai.known, for: .aiExplanations)
        newKnown.setKnown(wrongBook.known, for: .wrongBook)
        newKnown.setKnown(notes.known, for: .notes)
        newKnown.setKnown(sentences.known, for: .sentenceAnalyses)
        newKnown.setKnown(examRecords.known, for: .examRecords)
        newKnown.setKnown(studySessions.known, for: .studySessions)
        newKnown.setKnown(quizBuckets.known, for: .quizBuckets)
        newKnown.setKnown(examAnswers.known, for: .examAnswers)
        newKnown.setKnown(examSessions.known, for: .examSessions)
        newKnown.setKnown(examSessionAnswers.known, for: .examSessionAnswers)
        newKnown.setKnown(meta.known, for: .meta)

        let isFirstSync = knownMeta.isEmpty
        let outcome: String
        if anyLocalEdits && anyApplied {
            outcome = "已合并并上传"
        } else if anyLocalEdits {
            outcome = (isFirstSync && !hadRemoteEntries) ? "已上传本机数据" : "已上传本机更改"
        } else if anyApplied {
            outcome = (isFirstSync && hadRemoteEntries) ? "已加载云端数据" : "已加载云端更新"
        } else {
            outcome = "已同步"
        }
        return SyncComputation(
            newState: newState,
            newExamAnswers: newExamAnswers,
            newExamSessions: newExamSessions,
            writes: writes,
            known: newKnown,
            outcome: outcome
        )
    }

    private func handleSyncError(_ error: Error) {
        if let fileError = error as? SyncFileError {
            switch fileError {
            case .unavailable:
                markUnavailable(message: fileError.errorDescription ?? "同步文件夹不可用，请重新选择文件夹。", keepScope: false)
            case .corrupt(let message):
                errorMessage = message
            case .io(let message):
                errorMessage = message
            }
        } else if let localized = error as? LocalizedError, let description = localized.errorDescription {
            errorMessage = description
        } else {
            errorMessage = "同步失败：\(error.localizedDescription)"
        }
    }
}
