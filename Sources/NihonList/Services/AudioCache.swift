import Foundation
import Combine

/// Downloads pronunciation audio on demand from the R2 CDN and caches it locally.
/// 发音目录由词库决定：标准词库对应 NHK 真人发音（nhk/），扩展词库对应 TTS 合成音频（words/）。
final class AudioCache: ObservableObject {
    static let shared = AudioCache()

    // MARK: - 词库 → 发音目录

    /// 标准词为 NHK 真人录音，扩展词为 MojiTest TTS 合成音频，两者分别存放，不共用目录。
    func directory(for library: VocabLibrary) -> String {
        library == .standard ? "nhk" : "words"
    }

    func baseURL(for library: VocabLibrary) -> String {
        ResourceHost.audio(directory(for: library) + "/")
    }

    func audioLabel(for library: VocabLibrary) -> String {
        library == .standard ? "NHK 真人发音" : "TTS 合成发音"
    }

    // MARK: - 离线发音（批量下载当前词库）
    @Published private(set) var isDownloadingAll = false
    @Published private(set) var isCancellingDownload = false
    @Published private(set) var downloadAllLibrary: VocabLibrary?
    @Published private(set) var downloadAllCompleted = 0
    @Published private(set) var downloadAllTotal = 0
    @Published private(set) var downloadAllFailed = 0

    private let cacheRoot: URL
    private let session: URLSession
    private let bulkQueue = DispatchQueue(label: "com.cay.nihonlist.audio-bulk", qos: .utility)
    private let bulkLock = NSLock()
    private var bulkCancelRequested = false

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
    }

    // MARK: - Local cache

    private func directoryURL(for library: VocabLibrary) -> URL {
        cacheRoot.appendingPathComponent(directory(for: library), isDirectory: true)
    }

    func localURL(for id: String, library: VocabLibrary) -> URL {
        directoryURL(for: library).appendingPathComponent("\(id).mp3")
    }

    func cachedURL(for id: String, library: VocabLibrary) -> URL? {
        let url = localURL(for: id, library: library)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Returns the cached file immediately, or downloads it from the R2 directory for this library.
    /// Returns nil when the download fails (caller falls back to system TTS).
    func requestAudio(for id: String, library: VocabLibrary, completion: @escaping (URL?) -> Void) {
        if let cached = cachedURL(for: id, library: library) {
            completion(cached)
            return
        }
        guard let url = URL(string: baseURL(for: library) + "\(id).mp3") else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self, error == nil, let data, !data.isEmpty,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  Self.isMP3Data(data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let dest = self.localURL(for: id, library: library)
            try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: dest, options: .atomic)
            DispatchQueue.main.async { completion(dest) }
        }
        task.resume()
    }

    // MARK: - Offline batch download

    /// 一次下载指定词库下所有缺失的 `<id>.mp3`，用于离线发音。
    func downloadAll(ids: [String], library: VocabLibrary) {
        guard !isDownloadingAll, !ids.isEmpty else { return }
        try? FileManager.default.createDirectory(at: directoryURL(for: library), withIntermediateDirectories: true)

        let missing = ids.filter { cachedURL(for: $0, library: library) == nil }
        guard !missing.isEmpty else { return }
        let alreadyCached = ids.count - missing.count

        isDownloadingAll = true
        isCancellingDownload = false
        downloadAllLibrary = library
        downloadAllTotal = ids.count
        downloadAllCompleted = alreadyCached
        downloadAllFailed = 0

        bulkLock.lock()
        bulkCancelRequested = false
        bulkLock.unlock()

        bulkQueue.async { [weak self] in
            guard let self else { return }
            if !self.isBulkCancelled {
                let remaining = ids.filter { self.cachedURL(for: $0, library: library) == nil }
                self.downloadMissing(remaining, library: library)
            }
            DispatchQueue.main.async {
                self.isDownloadingAll = false
                self.isCancellingDownload = false
                self.downloadAllLibrary = nil
            }
        }
    }

    /// 停止批量下载。
    func cancelDownloadAll() {
        guard isDownloadingAll else { return }
        isCancellingDownload = true
        bulkLock.lock()
        bulkCancelRequested = true
        bulkLock.unlock()
    }

    private var isBulkCancelled: Bool {
        bulkLock.lock()
        defer { bulkLock.unlock() }
        return bulkCancelRequested
    }

    private func downloadMissing(_ missing: [String], library: VocabLibrary) {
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
                downloadOne(id: id, library: library) { success in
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

    private func downloadOne(id: String, library: VocabLibrary, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: baseURL(for: library) + "\(id).mp3") else {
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
            let dest = self.localURL(for: id, library: library)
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

    // MARK: - 缓存统计与清理

    func clearCache(for library: VocabLibrary) {
        try? FileManager.default.removeItem(at: directoryURL(for: library))
    }

    func clearCache() {
        guard let items = try? FileManager.default.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? FileManager.default.removeItem(at: item)
        }
    }

    var cachedCount: Int {
        VocabLibrary.allCases.reduce(0) { $0 + cachedCount(for: $1) }
    }

    var cachedBytes: Int64 {
        VocabLibrary.allCases.reduce(0) { $0 + cachedBytes(for: $1) }
    }

    func cachedCount(for library: VocabLibrary) -> Int {
        let dir = directoryURL(for: library)
        guard let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { return 0 }
        var count = 0
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "mp3" {
            count += 1
        }
        return count
    }

    func cachedBytes(for library: VocabLibrary) -> Int64 {
        let dir = directoryURL(for: library)
        guard let enumerator = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "mp3" {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}
