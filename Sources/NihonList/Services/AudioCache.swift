import Foundation
import Combine

/// 一个音源：Gitee 仓库根目录下的一个文件夹，存放 `<id>.mp3` 以及描述文件 `source.json`。
struct AudioSource: Codable, Identifiable, Hashable {
    /// 仓库中的文件夹名，例如 `audio`
    var id: String
    /// `source.json` 中的 `name`，用于界面显示
    var name: String
    /// `source.json` 中的 `description`（可选）
    var detail: String?
    /// `source.json` 中的 `order`（可选，数字越小越靠前）
    var order: Int?
    /// 该文件夹对应的 raw 目录前缀（以 `/` 结尾）
    var baseURL: String

    private enum CodingKeys: String, CodingKey {
        case id, name, detail, order, baseURL
    }
}

/// Downloads pronunciation audio on demand from the Gitee raw repository and caches it locally.
/// Sources are folder-based: each folder in the repo root holds a `source.json` metadata file.
/// At launch the app discovers the folders via the Gitee API and caches the resulting list.
final class AudioCache: ObservableObject {
    static let shared = AudioCache()

    // MARK: - Repository layout

    static let repoOwner = "ireinasuki"
    static let repoName = "listjp-audio"
    static let branch = "master"
    /// 每个音源文件夹里固定同名的描述文件
    static let metadataFileName = "source.json"

    static let apiRoot = "https://gitee.com/api/v5/repos/\(repoOwner)/\(repoName)/contents/"
    static let rawRoot = "https://gitee.com/\(repoOwner)/\(repoName)/raw/\(branch)/"

    /// 内置兜底音源：即使从未联网/检查失败，也能使用仓库的 nhk 文件夹。
    static let fallbackSource = AudioSource(
        id: "nhk",
        name: "NHK 真人发音",
        detail: nil,
        order: 0,
        baseURL: rawRoot + "nhk/"
    )

    private static let sourcesCacheKey = "audioSources.cache.v2"
    private static let selectedSourceKey = "selectedAudioSourceID"
    private static let lastRefreshAttemptKey = "audioSources.lastRefreshAttempt"

    // MARK: - Published state

    @Published private(set) var sources: [AudioSource]
    @Published private(set) var selectedSourceID: String
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastRefreshError: String?

    // 离线发音（批量下载当前音源）
    @Published private(set) var isDownloadingAll = false
    @Published private(set) var isCancellingDownload = false
    @Published private(set) var downloadAllPhase: String?
    @Published private(set) var downloadAllCompleted = 0
    @Published private(set) var downloadAllTotal = 0
    @Published private(set) var downloadAllFailed = 0

    private let defaults = UserDefaults.standard
    private let cacheRoot: URL
    private let session: URLSession
    private let bulkQueue = DispatchQueue(label: "com.cay.nihonlist.audio-bulk", qos: .utility)
    private let bulkLock = NSLock()
    private var bulkCancelRequested = false
    private var bulkActiveTask: URLSessionTask?

    init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let root = support.appendingPathComponent("NihonList/audio", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        cacheRoot = root

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)

        var initial: [AudioSource] = []
        if let data = defaults.data(forKey: Self.sourcesCacheKey),
           let decoded = try? JSONDecoder().decode([AudioSource].self, from: data),
           !decoded.isEmpty {
            initial = Self.sorted(decoded)
        } else {
            initial = [Self.fallbackSource]
        }
        sources = initial
        if let saved = defaults.string(forKey: Self.selectedSourceKey),
           initial.contains(where: { $0.id == saved }) {
            selectedSourceID = saved
        } else {
            selectedSourceID = initial[0].id
            defaults.set(selectedSourceID, forKey: Self.selectedSourceKey)
        }

        migrateLegacyCacheIfNeeded()
    }

    // MARK: - Source selection

    var selectedSource: AudioSource {
        sources.first(where: { $0.id == selectedSourceID }) ?? sources.first ?? Self.fallbackSource
    }

    var baseURL: String { selectedSource.baseURL }

    func selectSource(id: String) {
        guard sources.contains(where: { $0.id == id }) else { return }
        selectedSourceID = id
        defaults.set(id, forKey: Self.selectedSourceKey)
    }

    // MARK: - Source discovery

    /// 启动时最多每 6 小时检查一次，避免频繁请求 Gitee 接口；手动「重新检查音源」不受限制。
    func refreshSourcesIfNeeded() {
        if let last = defaults.object(forKey: Self.lastRefreshAttemptKey) as? Date,
           Date().timeIntervalSince(last) < 6 * 3600 {
            return
        }
        refreshSources()
    }

    /// 检查 Gitee 仓库根目录下的文件夹，读取各文件夹的 `source.json` 并缓存结果。
    /// 失败时保留上次缓存（或内置兜底音源）。
    func refreshSources(completion: ((Bool) -> Void)? = nil) {
        if isRefreshing {
            completion?(false)
            return
        }
        isRefreshing = true
        lastRefreshError = nil

        guard let url = URL(string: Self.apiRoot + "?ref=\(Self.branch)") else {
            isRefreshing = false
            markRefreshAttempt()
            lastRefreshError = "暂时无法更新音源"
            completion?(false)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            let fail: (String) -> Void = { message in
                DispatchQueue.main.async {
                    self.isRefreshing = false
                    self.markRefreshAttempt()
                    self.lastRefreshError = message
                    completion?(false)
                }
            }
            if let error {
                let offline = (error as NSError).domain == NSURLErrorDomain
                fail(offline ? "网络不可用，暂时无法更新音源" : "暂时无法更新音源")
                return
            }
            guard let http = response as? HTTPURLResponse else {
                fail("暂时无法更新音源")
                return
            }
            if http.statusCode == 403 || http.statusCode == 429 {
                fail("音源检查过于频繁，请稍后再试")
                return
            }
            guard (200..<300).contains(http.statusCode),
                  let data,
                  let items = try? JSONDecoder().decode([RepoItem].self, from: data) else {
                fail("暂时无法更新音源")
                return
            }

            let folders = items.filter { $0.type == "dir" }.map(\.name)
            guard !folders.isEmpty else {
                fail("仓库中没有音源文件夹")
                return
            }

            let collector = SourceCollector()
            let group = DispatchGroup()
            for folder in folders {
                guard let metaURL = self.metadataAPIURL(for: folder) else { continue }
                var metaRequest = URLRequest(url: metaURL)
                metaRequest.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
                metaRequest.cachePolicy = .reloadIgnoringLocalCacheData
                group.enter()
                self.session.dataTask(with: metaRequest) { data, response, error in
                    defer { group.leave() }
                    guard let data,
                          let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                          let file = try? JSONDecoder().decode(RepoFile.self, from: data),
                          let content = file.content,
                          let decoded = Data(base64Encoded: content, options: .ignoreUnknownCharacters),
                          let meta = try? JSONDecoder().decode(SourceMetadata.self, from: decoded) else {
                        return
                    }
                    let name = meta.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    let detail = meta.description?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let encodedFolder = folder.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? folder
                    let source = AudioSource(
                        id: folder,
                        name: name,
                        detail: (detail?.isEmpty ?? true) ? nil : detail,
                        order: meta.order,
                        baseURL: Self.rawRoot + encodedFolder + "/"
                    )
                    collector.append(source)
                }.resume()
            }

            group.notify(queue: .main) { [weak self] in
                guard let self else { return }
                self.isRefreshing = false
                self.markRefreshAttempt()
                let list = Self.sorted(collector.snapshot())
                if list.isEmpty {
                    self.lastRefreshError = "未找到可用音源"
                    completion?(false)
                    return
                }
                self.applySources(list)
                completion?(true)
            }
        }.resume()
    }

    private func markRefreshAttempt() {
        defaults.set(Date(), forKey: Self.lastRefreshAttemptKey)
    }

    private func metadataAPIURL(for folder: String) -> URL? {
        let encoded = folder.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? folder
        return URL(string: Self.apiRoot + encoded + "/" + Self.metadataFileName + "?ref=\(Self.branch)")
    }

    private func applySources(_ list: [AudioSource]) {
        sources = list
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: Self.sourcesCacheKey)
        }
        if !list.contains(where: { $0.id == selectedSourceID }) {
            selectedSourceID = list[0].id
            defaults.set(selectedSourceID, forKey: Self.selectedSourceKey)
        }
    }

    private static func sorted(_ items: [AudioSource]) -> [AudioSource] {
        items.sorted { lhs, rhs in
            let lo = lhs.order ?? Int.max
            let ro = rhs.order ?? Int.max
            if lo != ro { return lo < ro }
            return lhs.name.localizedCompare(rhs.name) == .orderedAscending
        }
    }

    // MARK: - Local cache

    private func sourceDirectory(for sourceID: String) -> URL {
        cacheRoot.appendingPathComponent(sourceID, isDirectory: true)
    }

    func localURL(for id: String, sourceID: String? = nil) -> URL {
        sourceDirectory(for: sourceID ?? selectedSource.id).appendingPathComponent("\(id).mp3")
    }

    func cachedURL(for id: String, sourceID: String? = nil) -> URL? {
        let url = localURL(for: id, sourceID: sourceID)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Returns the cached file immediately, or downloads it from the selected source and calls back on the main thread.
    /// Returns nil when the selected source has no audio for this id (caller falls back to TTS).
    func requestAudio(for id: String, completion: @escaping (URL?) -> Void) {
        let source = selectedSource
        if let cached = cachedURL(for: id, sourceID: source.id) {
            completion(cached)
            return
        }
        guard let url = URL(string: source.baseURL + "\(id).mp3") else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self, error == nil, let data, !data.isEmpty,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            // Reject HTML error pages returned with 200 by some mirrors.
            guard Self.isMP3Data(data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let dest = self.localURL(for: id, sourceID: source.id)
            try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: dest, options: .atomic)
            DispatchQueue.main.async { completion(dest) }
        }
        task.resume()
    }

    // MARK: - Offline batch download

    /// 一次下载当前音源下所有缺失的 `<id>.mp3`，用于离线发音。
    func downloadAll(ids: [String]) {
        guard !isDownloadingAll, !ids.isEmpty else { return }
        let source = selectedSource
        let sourceDir = sourceDirectory(for: source.id)
        try? FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)

        let missing = ids.filter { cachedURL(for: $0, sourceID: source.id) == nil }
        guard !missing.isEmpty else { return }
        let alreadyCached = ids.count - missing.count

        isDownloadingAll = true
        isCancellingDownload = false
        downloadAllPhase = nil
        downloadAllTotal = ids.count
        downloadAllCompleted = alreadyCached
        downloadAllFailed = 0

        bulkLock.lock()
        bulkCancelRequested = false
        bulkLock.unlock()

        bulkQueue.async { [weak self] in
            guard let self else { return }
            // 优先下载仓库打包的分卷 zip（一次请求包含几百个词），失败或缺失的词再逐个补下
            _ = self.downloadFromBundle(ids: ids, source: source)
            if !self.isBulkCancelled {
                let remaining = ids.filter { self.cachedURL(for: $0, sourceID: source.id) == nil }
                self.downloadMissing(remaining, source: source)
            }
            DispatchQueue.main.async {
                self.isDownloadingAll = false
                self.isCancellingDownload = false
                self.downloadAllPhase = nil
                self.setBulkTask(nil)
            }
        }
    }

    /// 停止批量下载（取消当前网络请求或解压，并在下一批前停止）。
    func cancelDownloadAll() {
        guard isDownloadingAll else { return }
        isCancellingDownload = true
        bulkLock.lock()
        bulkCancelRequested = true
        let task = bulkActiveTask
        bulkLock.unlock()
        task?.cancel()
    }

    private var isBulkCancelled: Bool {
        bulkLock.lock()
        defer { bulkLock.unlock() }
        return bulkCancelRequested
    }

    private func setBulkTask(_ task: URLSessionTask?) {
        bulkLock.lock()
        bulkActiveTask = task
        bulkLock.unlock()
    }

    private func setPhase(_ phase: String?) {
        DispatchQueue.main.async {
            self.downloadAllPhase = phase
        }
    }

    private func downloadMissing(_ missing: [String], source: AudioSource) {
        guard !missing.isEmpty else { return }
        let batchSize = 6
        var index = 0
        while index < missing.count && !isBulkCancelled {
            let end = min(index + batchSize, missing.count)
            let batch = Array(missing[index..<end])
            let group = DispatchGroup()
            for id in batch {
                if isBulkCancelled { break }
                group.enter()
                downloadOne(id: id, source: source) { success in
                    DispatchQueue.main.async {
                        self.downloadAllCompleted += 1
                        if !success { self.downloadAllFailed += 1 }
                    }
                    group.leave()
                }
            }
            group.wait()
            index = end
        }
    }

    private func downloadFromBundle(ids: [String], source: AudioSource) -> Bool {
        let encoded = source.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? source.id
        let base = Self.rawRoot + "bundles/" + encoded + "/"
        guard let indexURL = URL(string: base + "index.json"),
              let indexData = fetchDataSync(url: indexURL),
              let index = try? JSONDecoder().decode(AudioBundleIndex.self, from: indexData),
              !index.parts.isEmpty else {
            return false
        }

        let idSet = Set(ids)
        let fm = FileManager.default
        let destDir = sourceDirectory(for: source.id)
        try? fm.createDirectory(at: destDir, withIntermediateDirectories: true)

        for (offset, part) in index.parts.enumerated() {
            if isBulkCancelled { return true }
            guard let partURL = URL(string: base + part) else { continue }
            setPhase("下载压缩包 \(offset + 1)/\(index.parts.count)")
            let tmp = fm.temporaryDirectory.appendingPathComponent("nihonlist-\(UUID().uuidString).zip")
            let ok = fetchFileSync(url: partURL, dest: tmp)
            if !ok || isBulkCancelled {
                try? fm.removeItem(at: tmp)
                if isBulkCancelled { return true }
                continue
            }

            setPhase("解压中 \(offset + 1)/\(index.parts.count)")
            var pending = 0
            let flush: () -> Void = { [weak self] in
                guard let self, pending > 0 else { return }
                let count = pending
                pending = 0
                DispatchQueue.main.async {
                    self.downloadAllCompleted += count
                }
            }
            do {
                try StoredZip.extract(
                    archiveURL: tmp,
                    destination: destDir,
                    shouldContinue: { !self.isBulkCancelled },
                    onEntry: { filename in
                        let id = (filename as NSString).deletingPathExtension
                        if idSet.contains(id) {
                            pending += 1
                            if pending >= 20 { flush() }
                        }
                    }
                )
            } catch {
                // 取消或单个分卷异常时保留已解压文件，剩余缺失词由逐个下载补齐
            }
            flush()
            try? fm.removeItem(at: tmp)
        }
        return true
    }

    private func fetchDataSync(url: URL) -> Data? {
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let semaphore = DispatchSemaphore(value: 0)
        var result: Data?
        let task = session.dataTask(with: request) { data, response, error in
            if error == nil,
               let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let data {
                result = data
            }
            semaphore.signal()
        }
        setBulkTask(task)
        task.resume()
        semaphore.wait()
        setBulkTask(nil)
        return result
    }

    private func fetchFileSync(url: URL, dest: URL) -> Bool {
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let semaphore = DispatchSemaphore(value: 0)
        var success = false
        let task = session.downloadTask(with: request) { location, response, error in
            defer { semaphore.signal() }
            guard error == nil, let location,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return
            }
            let fm = FileManager.default
            try? fm.removeItem(at: dest)
            do {
                try fm.moveItem(at: location, to: dest)
                success = true
            } catch {
                success = false
            }
        }
        setBulkTask(task)
        task.resume()
        semaphore.wait()
        setBulkTask(nil)
        return success
    }

    private func downloadOne(id: String, source: AudioSource, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: source.baseURL + "\(id).mp3") else {
            completion(false)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { [weak self] data, response, error in
            guard let self,
                  error == nil, let data, !data.isEmpty,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  Self.isMP3Data(data) else {
                completion(false)
                return
            }
            let dest = self.localURL(for: id, sourceID: source.id)
            try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try data.write(to: dest, options: .atomic)
                completion(true)
            } catch {
                completion(false)
            }
        }.resume()
    }

    private static func isMP3Data(_ data: Data) -> Bool {
        data.prefix(3) == Data([0x49, 0x44, 0x33]) // ID3
            || data.prefix(2) == Data([0xFF, 0xFB]) // MPEG frame sync
            || data.prefix(2) == Data([0xFF, 0xF3])
    }

    func clearCache() {
        guard let items = try? FileManager.default.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? FileManager.default.removeItem(at: item)
        }
    }

    var cachedCount: Int {
        cachedCount(for: nil)
    }

    /// 指定音源目录下已缓存的 mp3 数量；传 nil 统计全部音源。
    func cachedCount(for sourceID: String?) -> Int {
        let dir = sourceID.map { sourceDirectory(for: $0) } ?? cacheRoot
        guard let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { return 0 }
        var count = 0
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "mp3" {
            count += 1
        }
        return count
    }

    /// 旧版本缓存兼容：根目录下的散装 mp3 归入 `nhk/`，且旧的 `audio/` 缓存目录重命名为 `nhk/`。
    private func migrateLegacyCacheIfNeeded() {
        let fm = FileManager.default
        let currentDir = sourceDirectory(for: Self.fallbackSource.id)
        try? fm.createDirectory(at: currentDir, withIntermediateDirectories: true)

        let legacyDir = sourceDirectory(for: "audio")
        if fm.fileExists(atPath: legacyDir.path) {
            if let files = try? fm.contentsOfDirectory(at: legacyDir, includingPropertiesForKeys: nil) {
                for file in files {
                    let dest = currentDir.appendingPathComponent(file.lastPathComponent)
                    if fm.fileExists(atPath: dest.path) {
                        try? fm.removeItem(at: file)
                    } else {
                        try? fm.moveItem(at: file, to: dest)
                    }
                }
            }
            try? fm.removeItem(at: legacyDir)
        }

        guard let items = try? fm.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil) else { return }
        let looseFiles = items.filter { $0.pathExtension.lowercased() == "mp3" }
        for file in looseFiles {
            let dest = currentDir.appendingPathComponent(file.lastPathComponent)
            if fm.fileExists(atPath: dest.path) {
                try? fm.removeItem(at: file)
            } else {
                try? fm.moveItem(at: file, to: dest)
            }
        }
    }
}

// MARK: - Gitee API response models

private struct RepoItem: Decodable {
    let type: String
    let name: String
}

private struct RepoFile: Decodable {
    let encoding: String?
    let content: String?
}

private struct SourceMetadata: Decodable {
    let name: String
    let description: String?
    let order: Int?
}

private struct AudioBundleIndex: Decodable {
    let parts: [String]
}

private final class SourceCollector {
    private let lock = NSLock()
    private var items: [AudioSource] = []

    func append(_ source: AudioSource) {
        lock.lock()
        items.append(source)
        lock.unlock()
    }

    func snapshot() -> [AudioSource] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}
