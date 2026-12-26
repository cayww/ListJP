import Foundation
import CryptoKit

// MARK: - Logical revisions

/// 逻辑版本：计数器 + 设备 ID，不依赖各设备系统时钟。
struct SyncRevision: Codable, Comparable, Hashable {
    let counter: UInt64
    let deviceID: UUID

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.counter == rhs.counter
            ? lhs.deviceID.uuidString < rhs.deviceID.uuidString
            : lhs.counter < rhs.counter
    }
}

/// 每台设备自己的领域文件信封；每台设备只写自己的目录，不直接改其它设备的文件。
struct SyncRecord<Payload: Codable>: Codable, Identifiable {
    let schemaVersion: Int
    let revision: SyncRevision
    let deviceName: String
    let updatedAt: Date
    let payload: Payload?

    var id: UUID { revision.deviceID }

    init(revision: SyncRevision, deviceName: String, updatedAt: Date = Date(), payload: Payload?) {
        schemaVersion = 1
        self.revision = revision
        self.deviceName = deviceName
        self.updatedAt = updatedAt
        self.payload = payload
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, revision, deviceName, updatedAt, payload
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion <= 1 else {
            throw SyncFileError.corrupt("同步文件版本较新，请先更新 App。")
        }
        revision = try c.decode(SyncRevision.self, forKey: .revision)
        deviceName = try c.decode(String.self, forKey: .deviceName)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        payload = try c.decodeIfPresent(Payload.self, forKey: .payload)
    }
}

enum SyncFileError: LocalizedError {
    case unavailable
    case corrupt(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "同步文件夹不可用，请重新选择文件夹。"
        case .corrupt(let message): return message
        case .io(let message): return "读写同步文件失败：\(message)"
        }
    }
}

// MARK: - Clock

/// 全局逻辑时钟：所有域共用一个 counter，观察远端后在本机编辑时取更大版本。
final class SyncRevisionClock {
    let deviceID: UUID
    let deviceName: String
    private let defaults: UserDefaults
    private var counter: UInt64
    private var lastPersistedCounter: UInt64
    private static let counterKey = "sync.clockCounter"

    init(defaults: UserDefaults = .standard, deviceID: UUID, deviceName: String) {
        self.defaults = defaults
        self.deviceID = deviceID
        self.deviceName = deviceName
        counter = (defaults.object(forKey: Self.counterKey) as? NSNumber)?.uint64Value ?? 0
        lastPersistedCounter = counter
    }

    func observe(_ incoming: UInt64) {
        counter = max(counter, incoming)
    }

    func observe(_ revision: SyncRevision) {
        observe(revision.counter)
    }

    func nextRevision() throws -> SyncRevision {
        let (next, overflow) = counter.addingReportingOverflow(1)
        guard !overflow else { throw SyncFileError.corrupt("同步版本号异常。") }
        counter = next
        return SyncRevision(counter: next, deviceID: deviceID)
    }

    func makeRecord<T: Codable>(_ payload: T?) throws -> SyncRecord<T> {
        let revision = try nextRevision()
        return SyncRecord(revision: revision, deviceName: deviceName, payload: payload)
    }

    func persistCounter() {
        guard counter != lastPersistedCounter else { return }
        defaults.set(NSNumber(value: counter), forKey: Self.counterKey)
        lastPersistedCounter = counter
    }
}

// MARK: - Known state & digests

/// 本机对某一条目上次同步时的摘要与版本；digest == nil 表示删除墓碑。
/// deletedAt 记录墓碑创建时间，用于按时间回收长期保留的墓碑（旧数据没有该字段时视为 nil，不回收）。
struct KnownEntry: Codable, Equatable {
    var digest: String?
    var revision: SyncRevision
    var deletedAt: Date? = nil
}

struct SyncKnownMeta: Codable, Equatable {
    var preferences: [String: KnownEntry] = [:]
    /// key 为 SyncDomain.rawValue。
    var collections: [String: [String: KnownEntry]] = [:]

    var isEmpty: Bool {
        preferences.isEmpty && collections.values.allSatisfy(\.isEmpty)
    }

    func known(for domain: SyncDomain) -> [String: KnownEntry] {
        collections[domain.rawValue] ?? [:]
    }

    mutating func setKnown(_ map: [String: KnownEntry], for domain: SyncDomain) {
        if map.isEmpty {
            collections.removeValue(forKey: domain.rawValue)
        } else {
            collections[domain.rawValue] = map
        }
    }
}

/// 条目信封；value == nil 为删除墓碑。
struct SyncedEntry<Value: Codable & Equatable>: Codable, Equatable {
    let value: Value?
    let revision: SyncRevision
    /// 墓碑创建时间（仅 value == nil 时有意义）；随条目一起传播，便于各设备按同一时间点回收。
    var deletedAt: Date? = nil

    init(value: Value?, revision: SyncRevision, deletedAt: Date? = nil) {
        self.value = value
        self.revision = revision
        self.deletedAt = deletedAt
    }
}

/// 练习作答同步条目：按「试卷 + 题目」逐题合并，避免同卷不同题的跨设备作答互相覆盖。
struct SyncedExamAnswer: Codable, Equatable {
    let examID: String
    let questionID: String
    let option: Int

    var key: String { "\(examID)\u{1F}\(questionID)" }
}

/// 一台设备对一个集合域的视图：每个条目自带最后一次编辑的版本。
struct SyncedMap<Value: Codable & Equatable>: Codable, Equatable {
    var entries: [String: SyncedEntry<Value>] = [:]
}

enum SyncDigest {
    static func hash<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(value)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Preferences JSON values

enum JSONValue: Codable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Int.self) { self = .int(v); return }
        if let v = try? c.decode(Double.self) { self = .double(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "不支持的 JSON 值")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

enum SyncSettingsCodec {
    static func settingsFields(_ settings: AppSettings) -> [String: JSONValue] {
        guard let data = try? JSONEncoder().encode(settings),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object(let fields) = value else { return [:] }
        return fields
    }

    static func settings(fromFields fields: [String: JSONValue]) -> AppSettings {
        var merged = settingsFields(AppSettings())
        for (key, value) in fields { merged[key] = value }
        guard let data = try? JSONEncoder().encode(JSONValue.object(merged)),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }
}

// MARK: - Domain files

enum SyncDomain: String, CaseIterable {
    case preferences
    case wordStates = "word-states"
    case grammarStates = "grammar-states"
    case wordPlans = "word-plans"
    case grammarPlans = "grammar-plans"
    case studyLog = "study-log"
    case aiExplanations = "ai-explanations"
    case wrongBook = "wrong-book"
    case notes
    case sentenceAnalyses = "sentence-analyses"
    case examRecords = "exam-records"
    case studySessions = "study-sessions"
    case quizBuckets = "quiz-buckets"
    case examAnswers = "exam-answers"
    case examSessions = "exam-sessions"
    case examSessionAnswers = "exam-session-answers"
    case meta

    var fileName: String { rawValue + ".json" }
}

/// 目录读写：Devices/<deviceID>/<domain>.json，只读所有者之外的设备文件并合并。
enum SyncFileStore {
    static let devicesDirectoryName = "Devices"

    static func devicesDirectory(in folder: URL) -> URL {
        folder.appendingPathComponent(devicesDirectoryName, isDirectory: true)
    }

    static func deviceDirectory(in folder: URL, deviceID: UUID) -> URL {
        devicesDirectory(in: folder).appendingPathComponent(deviceID.uuidString, isDirectory: true)
    }

    static func domainFile(in folder: URL, deviceID: UUID, domain: SyncDomain) -> URL {
        deviceDirectory(in: folder, deviceID: deviceID).appendingPathComponent(domain.fileName)
    }

    static var knownMetaURL: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        return base.appendingPathComponent("NihonList", isDirectory: true).appendingPathComponent("sync-known.json")
    }

    static func loadKnownMeta() -> SyncKnownMeta {
        guard let data = try? Data(contentsOf: knownMetaURL),
              let meta = try? JSONDecoder().decode(SyncKnownMeta.self, from: data) else {
            return SyncKnownMeta()
        }
        return meta
    }

    static func saveKnownMeta(_ meta: SyncKnownMeta) throws {
        let url = knownMetaURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(meta).write(to: url, options: .atomic)
    }

    static func ensureFolder(_ folder: URL) throws {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw SyncFileError.unavailable
        }
    }

    private static func placeholderURL(for url: URL) -> URL {
        url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).icloud")
    }

    /// iCloud 把未下载的目录/文件表示为隐藏的 `.<name>.icloud` 占位；反推对应的逻辑路径。
    private static func logicalURL(forICloudPlaceholder entry: URL) -> URL? {
        let name = entry.lastPathComponent
        let suffix = ".icloud"
        guard name.hasPrefix("."), name.hasSuffix(suffix) else { return nil }
        let base = String(name.dropFirst().dropLast(suffix.count))
        guard !base.isEmpty else { return nil }
        return entry.deletingLastPathComponent().appendingPathComponent(base)
    }

    private static let cloudResourceKeys: Set<URLResourceKey> = [
        .isUbiquitousItemKey,
        .ubiquitousItemDownloadingStatusKey,
        .ubiquitousItemIsDownloadingKey,
    ]

    private static func isItemReady(_ url: URL) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return false }
        guard let values = try? url.resourceValues(forKeys: cloudResourceKeys),
              values.isUbiquitousItem == true else { return true }
        // 系统未提供下载状态时按本地文件可用处理，避免 nil 把可读文件判成未下载。
        guard let status = values.ubiquitousItemDownloadingStatus else { return true }
        return status == .current && values.ubiquitousItemIsDownloading != true
    }

    private static func isItemPending(_ url: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: placeholderURL(for: url).path) { return true }
        guard fm.fileExists(atPath: url.path) else { return false }
        guard let values = try? url.resourceValues(forKeys: cloudResourceKeys),
              values.isUbiquitousItem == true else { return false }
        if values.ubiquitousItemIsDownloading == true { return true }
        guard let status = values.ubiquitousItemDownloadingStatus else { return false }
        return status != .current
    }

    @discardableResult
    private static func startDownloadIfNeeded(_ url: URL) -> Bool {
        let fm = FileManager.default
        let placeholder = placeholderURL(for: url)
        let hasPlaceholder = fm.fileExists(atPath: placeholder.path)
        var needsDownload = hasPlaceholder
        if !needsDownload, fm.fileExists(atPath: url.path),
           let values = try? url.resourceValues(forKeys: cloudResourceKeys),
           values.isUbiquitousItem == true {
           let isDownloading = values.ubiquitousItemIsDownloading == true
           let status = values.ubiquitousItemDownloadingStatus
           if isDownloading || (status != nil && status != .current) {
               needsDownload = true
           }
        }
        guard needsDownload else { return false }
        try? fm.startDownloadingUbiquitousItem(at: url)
        if hasPlaceholder {
            try? fm.startDownloadingUbiquitousItem(at: placeholder)
        }
        return true
    }

    /// 主动让 iCloud 检查 Devices、各设备目录与领域文件是否有云端新版本。
    /// 只检查本地已存在文件的状态不够：另一设备修改（尤其 notes.json 仅新增手写墨迹）后，
    /// 本机可能仍显示 `.current` 且保留旧内容，需要显式请求下载最新版。
    private static func requestCloudRefresh(in devices: URL, excludingDeviceID: UUID?) -> Bool {
        let fm = FileManager.default
        var requested = false
        func isOwnDeviceDirectory(_ url: URL) -> Bool {
            guard let excludingDeviceID else { return false }
            return url.lastPathComponent.caseInsensitiveCompare(excludingDeviceID.uuidString) == .orderedSame
        }
        func request(_ url: URL, marksNeedsObservation: Bool = true) {
            let placeholder = placeholderURL(for: url)
            guard fm.fileExists(atPath: url.path) || fm.fileExists(atPath: placeholder.path) else { return }
            try? fm.startDownloadingUbiquitousItem(at: url)
            if fm.fileExists(atPath: placeholder.path) {
                try? fm.startDownloadingUbiquitousItem(at: placeholder)
            }
            if marksNeedsObservation {
                requested = true
            }
        }
        let devicesWasPending = isItemPending(devices)
        // 唤醒 Devices 目录本身通常不代表有远端变更，避免单设备同步固定等待；
        // 但 Devices 仍处于 iCloud 占位 / 下载中时，新远端设备目录可能稍后才展开，需要保留观察窗口。
        request(devices, marksNeedsObservation: false)
        let entries = (try? fm.contentsOfDirectory(
            at: devices,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        )) ?? []
        for entry in entries {
            if entry.lastPathComponent == ".DS_Store" { continue }
            if let logical = logicalURL(forICloudPlaceholder: entry) {
                if !isOwnDeviceDirectory(logical) {
                    request(logical)
                }
                continue
            }
            guard (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            guard !isOwnDeviceDirectory(entry) else { continue }
            request(entry)
            for domain in SyncDomain.allCases {
                request(entry.appendingPathComponent(domain.fileName))
            }
        }
        return requested || devicesWasPending
    }

    /// 判断目录条目中是否包含当前设备以外的设备目录（含尚未展开的 iCloud 占位）。
    static func hasRemoteDeviceEntries(_ entries: [URL], excludingDeviceID: UUID?) -> Bool {
        entries.contains { entry in
            guard entry.lastPathComponent != ".DS_Store" else { return false }
            guard let excludingDeviceID else { return true }
            let logical = logicalURL(forICloudPlaceholder: entry) ?? entry
            return logical.lastPathComponent.caseInsensitiveCompare(excludingDeviceID.uuidString) != .orderedSame
        }
    }

    static func ensureDownloaded(_ url: URL) async {
        startDownloadIfNeeded(url)
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if isItemReady(url) { return }
            guard isItemPending(url) else { return }
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    static func clearConflicts(_ url: URL) {
        for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? [] {
            version.isResolved = true
        }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }

    private static let uploadResourceKeys: Set<URLResourceKey> = [
        .isUbiquitousItemKey,
        .ubiquitousItemIsUploadedKey,
        .ubiquitousItemIsUploadingKey,
    ]

    /// 本机目录下是否还有领域文件尚未完成 iCloud 上传。
    /// 元数据缺失或目录暂时无法读取时按「仍待上传」处理，未知状态不能当作已完成。
    static func hasPendingUploads(in folder: URL, deviceID: UUID) -> Bool {
        let dir = deviceDirectory(in: folder, deviceID: deviceID)
        guard FileManager.default.fileExists(atPath: dir.path) else { return false }
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: Array(uploadResourceKeys),
            options: [.skipsHiddenFiles]
        ) else { return true }
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: uploadResourceKeys) else { return true }
            guard values.isUbiquitousItem != false else { continue }
            if values.ubiquitousItemIsUploaded != true || values.ubiquitousItemIsUploading == true {
                return true
            }
        }
        return false
    }

    /// 等待本机领域文件上传完成；timeout 为 0 时只检查一次。
    static func waitForUploads(in folder: URL, deviceID: UUID, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(max(timeout, 0))
        while true {
            if !hasPendingUploads(in: folder, deviceID: deviceID) { return true }
            if Date() >= deadline || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(350))
        }
    }

    static func readCoordinatedData(at url: URL) async throws -> Data? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) || fm.fileExists(atPath: placeholderURL(for: url).path) else { return nil }
        await ensureDownloaded(url)
        // 仍在从 iCloud 下载的文件留给下一轮同步，不阻塞其他领域合并。
        guard isItemReady(url) else { return nil }
        var coordError: NSError?
        var readError: Error?
        var data: Data?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { newURL in
            do { data = try Data(contentsOf: newURL) } catch { readError = error }
        }
        if let coordError { throw SyncFileError.io(coordError.localizedDescription) }
        if let readError { throw SyncFileError.io(readError.localizedDescription) }
        guard let data else { throw SyncFileError.io("无法读取同步文件") }
        clearConflicts(url)
        return data
    }

    static func readAllDomainFiles(in folder: URL, excludingDeviceID: UUID? = nil) async throws -> (
        files: [SyncDomain: [Data]],
        hasPendingDownloads: Bool
    ) {
        try ensureFolder(folder)
        let fm = FileManager.default
        let devices = devicesDirectory(in: folder)

        // 共享文件夹里其他设备的目录可能仍只是 iCloud 占位（隐藏 `.UUID.icloud`），
        // 必须由 App 主动触发下载，不能依赖用户先到「文件」App 手动下载整个目录。
        if !fm.fileExists(atPath: devices.path) {
            guard fm.fileExists(atPath: placeholderURL(for: devices).path) else {
                return (files: [:], hasPendingDownloads: false)
            }
            startDownloadIfNeeded(devices)
            let deadline = Date().addingTimeInterval(15)
            while !fm.fileExists(atPath: devices.path), Date() < deadline {
                guard !Task.isCancelled else { return (files: [:], hasPendingDownloads: true) }
                try? await Task.sleep(for: .milliseconds(250))
            }
            if !fm.fileExists(atPath: devices.path) {
                return (files: [:], hasPendingDownloads: true)
            }
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: devices.path, isDirectory: &isDir), isDir.boolValue else {
            return (files: [:], hasPendingDownloads: false)
        }

        // 有远端设备需要刷新时保留观察窗口，持续等目录出现新条目；不能只睡一次固定时长，
        // 否则慢网络下目录尚未展开就提前读取旧文件并标记「已同步」。单设备没有远端目录时不额外等待。
        let refreshRequested = requestCloudRefresh(in: devices, excludingDeviceID: excludingDeviceID)
        let refreshGraceDeadline = refreshRequested ? Date().addingTimeInterval(1.5) : Date()
        startDownloadIfNeeded(devices)
        var requestedDownloads = Set<String>()
        func requestDownload(_ url: URL) {
            let key = url.standardizedFileURL.path
            guard !requestedDownloads.contains(key) else { return }
            if Self.startDownloadIfNeeded(url) {
                requestedDownloads.insert(key)
            }
        }
        var hasPendingDownloads = false
        var quietRounds = 0
        var lastEntrySignature: Set<String> = []
        let deadline = Date().addingTimeInterval(20)
        while true {
            let entries = (try? fm.contentsOfDirectory(
                at: devices,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: []
            )) ?? []
            // 目录本身可能已存在但内容尚未展开，也必须算作 pending，否则空列表会提前结束等待。
            var pending = isItemPending(devices)
            for entry in entries {
                if entry.lastPathComponent == ".DS_Store" { continue }
                if let logical = logicalURL(forICloudPlaceholder: entry) {
                    requestDownload(logical)
                    pending = true
                    continue
                }
                guard (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                requestDownload(entry)
                if isItemPending(entry) { pending = true }
                for domain in SyncDomain.allCases {
                    let file = entry.appendingPathComponent(domain.fileName)
                    requestDownload(file)
                    if isItemPending(file) { pending = true }
                }
            }
            let signature = Set(entries.map(\.lastPathComponent))
            let hasRemoteEntries = Self.hasRemoteDeviceEntries(entries, excludingDeviceID: excludingDeviceID)
            // 单设备（没有远端设备目录）、没有待下载项且无需云端刷新观察时，本地内容已就绪，直接结束等待。
            if !pending, !hasRemoteEntries, !refreshRequested {
                hasPendingDownloads = false
                break
            }
            if pending {
                quietRounds = 0
            } else if signature != lastEntrySignature || Date() < refreshGraceDeadline {
                quietRounds = 0
            } else {
                quietRounds += 1
            }
            lastEntrySignature = signature
            if quietRounds >= 3 || Date() >= deadline || Task.isCancelled {
                hasPendingDownloads = pending
                break
            }
            try? await Task.sleep(for: .milliseconds(250))
        }

        let dirs = (try? fm.contentsOfDirectory(
            at: devices,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ))?.filter {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        } ?? []
        var result: [SyncDomain: [Data]] = [:]
        for domain in SyncDomain.allCases {
            var dataList: [Data] = []
            for dir in dirs {
                let file = dir.appendingPathComponent(domain.fileName)
                // 已经等待过一轮下载；仍未就绪的文件留给下一轮同步并标记 pending。
                guard isItemReady(file) else {
                    if isItemPending(file) { hasPendingDownloads = true }
                    continue
                }
                if let data = try await readCoordinatedData(at: file) {
                    dataList.append(data)
                }
            }
            if !dataList.isEmpty { result[domain] = dataList }
        }
        return (files: result, hasPendingDownloads: hasPendingDownloads)
    }

    static func writeDomain<T: Codable>(_ record: SyncRecord<T>, domain: SyncDomain, in folder: URL, deviceID: UUID) throws {
        try writeDomainData(try JSONEncoder().encode(record), domain: domain, in: folder, deviceID: deviceID)
    }

    static func writeDomainData(_ data: Data, domain: SyncDomain, in folder: URL, deviceID: UUID) throws {
        try ensureFolder(folder)
        let dir = deviceDirectory(in: folder, deviceID: deviceID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(domain.fileName)
        var coordError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator()
        let existsInCloudOrDisk = FileManager.default.fileExists(atPath: url.path)
            || FileManager.default.fileExists(atPath: placeholderURL(for: url).path)
        let options: NSFileCoordinator.WritingOptions = existsInCloudOrDisk ? .forReplacing : []
        coordinator.coordinate(writingItemAt: url, options: options, error: &coordError) { newURL in
            do { try data.write(to: newURL, options: .atomic) } catch { writeError = error }
        }
        if let coordError { throw SyncFileError.io(coordError.localizedDescription) }
        if let writeError { throw SyncFileError.io(writeError.localizedDescription) }
        clearConflicts(url)
    }

}

// MARK: - Merge results

struct CollectionMergeResult<Value: Codable & Equatable> {
    var items: [String: Value]
    var known: [String: KnownEntry]
    var payload: SyncedMap<Value>
    var needsPublish: Bool
    var localEdits: Bool
}

struct PreferencesMergeResult {
    var settings: AppSettings
    var known: [String: KnownEntry]
    var payload: SyncedMap<JSONValue>
    var needsPublish: Bool
    var localEdits: Bool
}

enum SyncMergeEngine {
    /// 删除墓碑的保留时长：超过该时间的墓碑在合并时被回收，避免 sync-known 与设备文件随删除操作无限增长。
    /// 远端设备离线超过该时长后重新同步，可能让已删除条目重新出现，因此取值足够长。
    static let tombstoneRetention: TimeInterval = 180 * 24 * 60 * 60

    /// 集合域：读远端所有设备的文件，观察版本，记录本机改动，按条目 LWW 合并，生成自己的发布视图。
    static func mergeCollection<Value: Codable & Equatable>(
        domain: SyncDomain,
        localItems: [String: Value],
        known: [String: KnownEntry],
        records: [SyncRecord<SyncedMap<Value>>],
        clock: SyncRevisionClock
    ) throws -> CollectionMergeResult<Value> {
        for record in records {
            clock.observe(record.revision)
            if let payload = record.payload {
                for entry in payload.entries.values { clock.observe(entry.revision) }
            }
        }

        var known = known
        var localEdits = false
        for (key, value) in localItems {
            let digest = SyncDigest.hash(value)
            if known[key]?.digest != digest {
                known[key] = KnownEntry(digest: digest, revision: try clock.nextRevision())
                localEdits = true
            }
        }
        let now = Date()
        for key in Array(known.keys) where known[key]?.digest != nil && localItems[key] == nil {
            known[key] = KnownEntry(digest: nil, revision: try clock.nextRevision(), deletedAt: now)
            localEdits = true
        }

        var winners: [String: SyncedEntry<Value>] = [:]
        for (key, entry) in known {
            if entry.digest == nil {
                winners[key] = SyncedEntry(value: nil, revision: entry.revision, deletedAt: entry.deletedAt)
            } else if let value = localItems[key] {
                winners[key] = SyncedEntry(value: value, revision: entry.revision)
            }
        }
        for record in records {
            guard let payload = record.payload else { continue }
            for (key, entry) in payload.entries {
                if let current = winners[key], !(current.revision < entry.revision) { continue }
                winners[key] = entry
            }
        }
        // 墓碑回收：保留足够久（默认 180 天）确保各设备都已读到删除；更早的直接从结果与本机发布视图移除。
        let tombstoneCutoff = now.addingTimeInterval(-SyncMergeEngine.tombstoneRetention)
        winners = winners.filter { _, entry in
            guard entry.value == nil, let deletedAt = entry.deletedAt else { return true }
            return deletedAt >= tombstoneCutoff
        }

        var items: [String: Value] = [:]
        var newKnown: [String: KnownEntry] = [:]
        for (key, entry) in winners {
            if let value = entry.value {
                items[key] = value
                newKnown[key] = KnownEntry(digest: SyncDigest.hash(value), revision: entry.revision)
            } else {
                newKnown[key] = KnownEntry(digest: nil, revision: entry.revision, deletedAt: entry.deletedAt)
            }
        }

        var ownEntries: [String: SyncedEntry<Value>] = [:]
        for (key, entry) in newKnown {
            if entry.digest == nil {
                ownEntries[key] = SyncedEntry(value: nil, revision: entry.revision, deletedAt: entry.deletedAt)
            } else if let value = items[key] {
                ownEntries[key] = SyncedEntry(value: value, revision: entry.revision)
            }
        }
        let payload = SyncedMap(entries: ownEntries)
        let ownRecord = records.filter { $0.id == clock.deviceID }.max { $0.revision < $1.revision }
        let ownRevisions = ownRecord?.payload?.entries.mapValues(\.revision) ?? [:]
        let newRevisions = ownEntries.mapValues(\.revision)
        let needsPublish = !ownEntries.isEmpty && (ownRecord == nil || ownRevisions != newRevisions)
        return CollectionMergeResult(items: items, known: newKnown, payload: payload, needsPublish: needsPublish, localEdits: localEdits)
    }

    /// 偏好设置：按字段 LWW；首次连接时云端已有字段覆盖本机默认，云端没有的字段由本机补齐。
    static func mergePreferences(
        local: AppSettings,
        known: [String: KnownEntry],
        records: [SyncRecord<SyncedMap<JSONValue>>],
        clock: SyncRevisionClock
    ) throws -> PreferencesMergeResult {
        for record in records {
            clock.observe(record.revision)
            if let payload = record.payload {
                for entry in payload.entries.values { clock.observe(entry.revision) }
            }
        }

        let localFields = SyncSettingsCodec.settingsFields(local)
        var known = known
        var localEdits = false
        var winners: [String: SyncedEntry<JSONValue>] = [:]

        if known.isEmpty {
            // 首次连接：先取云端字段
            for record in records {
                guard let payload = record.payload else { continue }
                for (key, entry) in payload.entries {
                    if let current = winners[key], !(current.revision < entry.revision) { continue }
                    winners[key] = entry
                }
            }
            // 云端没有的本机字段补上
            for (key, value) in localFields where winners[key] == nil {
                winners[key] = SyncedEntry(value: value, revision: try clock.nextRevision())
                localEdits = true
            }
        } else {
            for (key, value) in localFields {
                let digest = SyncDigest.hash(value)
                if known[key]?.digest != digest {
                    known[key] = KnownEntry(digest: digest, revision: try clock.nextRevision())
                    localEdits = true
                }
            }
            let deleteTime = Date()
            for key in Array(known.keys) where known[key]?.digest != nil && localFields[key] == nil {
                known[key] = KnownEntry(digest: nil, revision: try clock.nextRevision(), deletedAt: deleteTime)
                localEdits = true
            }
            for (key, entry) in known {
                if entry.digest == nil {
                    winners[key] = SyncedEntry(value: nil, revision: entry.revision, deletedAt: entry.deletedAt)
                } else if let value = localFields[key] {
                    winners[key] = SyncedEntry(value: value, revision: entry.revision)
                }
            }
            for record in records {
                guard let payload = record.payload else { continue }
                for (key, entry) in payload.entries {
                    if let current = winners[key], !(current.revision < entry.revision) { continue }
                    winners[key] = entry
                }
            }
        }

        // 与集合域相同：按 deletedAt 回收过期墓碑。
        let tombstoneCutoff = Date().addingTimeInterval(-Self.tombstoneRetention)
        winners = winners.filter { _, entry in
            guard entry.value == nil, let deletedAt = entry.deletedAt else { return true }
            return deletedAt >= tombstoneCutoff
        }

        var mergedFields: [String: JSONValue] = [:]
        var newKnown: [String: KnownEntry] = [:]
        for (key, entry) in winners {
            if let value = entry.value {
                mergedFields[key] = value
                newKnown[key] = KnownEntry(digest: SyncDigest.hash(value), revision: entry.revision)
            } else {
                newKnown[key] = KnownEntry(digest: nil, revision: entry.revision, deletedAt: entry.deletedAt)
            }
        }
        let mergedSettings = SyncSettingsCodec.settings(fromFields: mergedFields)

        var ownEntries: [String: SyncedEntry<JSONValue>] = [:]
        for (key, entry) in newKnown {
            if entry.digest == nil {
                ownEntries[key] = SyncedEntry(value: nil, revision: entry.revision, deletedAt: entry.deletedAt)
            } else if let value = mergedFields[key] {
                ownEntries[key] = SyncedEntry(value: value, revision: entry.revision)
            }
        }
        let payload = SyncedMap(entries: ownEntries)
        let ownRecord = records.filter { $0.id == clock.deviceID }.max { $0.revision < $1.revision }
        let ownRevisions = ownRecord?.payload?.entries.mapValues(\.revision) ?? [:]
        let newRevisions = ownEntries.mapValues(\.revision)
        let needsPublish = !ownEntries.isEmpty && (ownRecord == nil || ownRevisions != newRevisions)
        return PreferencesMergeResult(settings: mergedSettings, known: newKnown, payload: payload, needsPublish: needsPublish, localEdits: localEdits)
    }
}
