import Foundation
import Combine
import CryptoKit

/// 例句 / 语法句型音频缓存。
/// 通过 App 内置的 `example_audio_map.json`（文本 → R2 相对路径）定位音频，
/// 命中则下载并缓存到本地，未命中由调用方回退系统 TTS。
final class ExampleAudioCache: ObservableObject {
    static let shared = ExampleAudioCache()

    enum BatchKind {
        case examples
        case grammar
    }

    // MARK: - 缓存统计（词例句与语法发音分开统计）

    @Published private(set) var cachedCount = 0
    @Published private(set) var cachedBytes: Int64 = 0
    @Published private(set) var exampleCachedCount = 0
    @Published private(set) var exampleCachedBytes: Int64 = 0
    @Published private(set) var grammarCachedCount = 0
    @Published private(set) var grammarCachedBytes: Int64 = 0

    // MARK: - 批量预下载状态

    @Published private(set) var downloadKind: BatchKind?
    @Published private(set) var isCancellingDownload = false
    @Published private(set) var downloadCompleted = 0
    @Published private(set) var downloadTotal = 0
    @Published private(set) var downloadFailed = 0

    var isDownloadingExamples: Bool { downloadKind == .examples }
    var isDownloadingGrammar: Bool { downloadKind == .grammar }

    private let cacheRoot: URL
    private let map: [String: String]
    private let exampleItems: [(key: String, path: String)]
    private let grammarItems: [(key: String, path: String)]
    private let grammarFileNames: Set<String>
    private let session: URLSession

    private let bulkQueue = DispatchQueue(label: "com.cay.nihonlist.example-audio-bulk", qos: .utility)
    private let bulkLock = NSLock()
    private var bulkCancelRequested = false

    var exampleTotalCount: Int { exampleItems.count }
    var grammarTotalCount: Int { grammarItems.count }

    init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        cacheRoot = support.appendingPathComponent("NihonList/audio/examples", isDirectory: true)
        try? fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)

        if let url = Bundle.module.url(forResource: "example_audio_map", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            map = decoded
        } else {
            map = [:]
        }

        let all = map.map { (key: $0.key, path: $0.value) }
        let grammar = all
            .filter { $0.path.hasPrefix("grammar/") }
            .sorted { $0.key < $1.key }
        grammarItems = grammar
        exampleItems = all.filter { !$0.path.hasPrefix("grammar/") }
        grammarFileNames = Set(grammar.map { Self.fileName(for: $0.key) })
        refreshStats()
    }

    // MARK: - 播放音频

    /// 内置映射表里是否有这条例句 / 句型的音频。
    func hasAudio(for text: String) -> Bool {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !key.isEmpty && map[key] != nil
    }

    /// 查表并获取例句音频：命中则返回本地 URL，未命中 / 下载失败返回 nil（调用方回退系统 TTS）。
    func requestAudio(for text: String, completion: @escaping (URL?) -> Void) {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, let relativePath = map[key],
              let url = URL(string: ResourceHost.audio(relativePath)) else {
            completion(nil)
            return
        }
        if let cached = cachedURL(for: key) {
            completion(cached)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { [weak self] data, response, error in
            guard let self, error == nil, let data, !data.isEmpty,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  Self.isMP3Data(data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let dest = self.localURL(for: key)
            try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: dest, options: .atomic)
            DispatchQueue.main.async {
                self.refreshStats()
                completion(dest)
            }
        }.resume()
    }

    // MARK: - 批量预下载

    /// 一次下载全部单词例句发音（已缓存的自动跳过）。
    func downloadAllExamples() {
        startDownload(.examples)
    }

    /// 一次下载全部 `grammar/` 语法句型与例句发音（已缓存的自动跳过）。
    func downloadAllGrammar() {
        startDownload(.grammar)
    }

    private func startDownload(_ kind: BatchKind) {
        guard downloadKind == nil else { return }
        let all = kind == .grammar ? grammarItems : exampleItems
        guard !all.isEmpty else { return }

        let missing = all.filter { cachedURL(for: $0.key) == nil }
        guard !missing.isEmpty else { return }

        downloadKind = kind
        isCancellingDownload = false
        downloadTotal = all.count
        downloadCompleted = all.count - missing.count
        downloadFailed = 0

        bulkLock.lock()
        bulkCancelRequested = false
        bulkLock.unlock()

        bulkQueue.async { [weak self] in
            guard let self else { return }
            if !self.isBulkCancelled {
                let remaining = all.filter { self.cachedURL(for: $0.key) == nil }
                self.downloadMissing(remaining)
            }
            DispatchQueue.main.async {
                self.downloadKind = nil
                self.isCancellingDownload = false
                self.refreshStats()
            }
        }
    }

    /// 停止批量下载。
    func cancelDownload() {
        guard downloadKind != nil else { return }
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

    private func downloadMissing(_ missing: [(key: String, path: String)]) {
        guard !missing.isEmpty else { return }
        let batchSize = 6
        var index = 0
        while index < missing.count && !isBulkCancelled {
            let end = min(index + batchSize, missing.count)
            let batch = Array(missing[index..<end])
            let group = DispatchGroup()
            for item in batch {
                if isBulkCancelled { break }
                group.enter()
                downloadOne(item: item) { success in
                    DispatchQueue.main.async {
                        self.downloadCompleted += 1
                        if !success { self.downloadFailed += 1 }
                    }
                    group.leave()
                }
            }
            group.wait()
            index = end
        }
    }

    private func downloadOne(item: (key: String, path: String), completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: ResourceHost.audio(item.path)) else {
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
            let dest = self.localURL(for: item.key)
            try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try data.write(to: dest, options: .atomic)
                completion(true)
            } catch {
                completion(false)
            }
        }.resume()
    }

    // MARK: - 本地路径

    /// 用文本 SHA256 作为本地缓存文件名，避免长句或特殊字符影响路径。
    private static func fileName(for text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined() + ".mp3"
    }

    private func localURL(for text: String) -> URL {
        cacheRoot.appendingPathComponent(Self.fileName(for: text))
    }

    private func cachedURL(for text: String) -> URL? {
        let url = localURL(for: text)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func isMP3Data(_ data: Data) -> Bool {
        data.prefix(3) == Data([0x49, 0x44, 0x33])
            || data.prefix(2) == Data([0xFF, 0xFB])
            || data.prefix(2) == Data([0xFF, 0xF3])
    }

    // MARK: - 统计与清理

    func refreshStats() {
        guard let enumerator = FileManager.default.enumerator(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            cachedCount = 0
            cachedBytes = 0
            exampleCachedCount = 0
            exampleCachedBytes = 0
            grammarCachedCount = 0
            grammarCachedBytes = 0
            return
        }
        var count = 0
        var total: Int64 = 0
        var exampleCount = 0
        var exampleTotal: Int64 = 0
        var grammarCount = 0
        var grammarTotal: Int64 = 0
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "mp3" {
            let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            count += 1
            total += size
            if grammarFileNames.contains(url.lastPathComponent) {
                grammarCount += 1
                grammarTotal += size
            } else {
                exampleCount += 1
                exampleTotal += size
            }
        }
        cachedCount = count
        cachedBytes = total
        exampleCachedCount = exampleCount
        exampleCachedBytes = exampleTotal
        grammarCachedCount = grammarCount
        grammarCachedBytes = grammarTotal
    }

    /// 只清理单词例句发音，不影响语法发音。
    func clearExampleCache() {
        removeCachedFiles { !grammarFileNames.contains($0) }
    }

    /// 只清理语法发音，不影响单词例句发音。
    func clearGrammarCache() {
        removeCachedFiles { grammarFileNames.contains($0) }
    }

    /// 清理全部例句与语法发音缓存。
    func clearCache() {
        try? FileManager.default.removeItem(at: cacheRoot)
        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        refreshStats()
    }

    private func removeCachedFiles(where shouldRemove: (String) -> Bool) {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: cacheRoot,
            includingPropertiesForKeys: nil
        ) else { return }
        for url in urls where url.pathExtension.lowercased() == "mp3" && shouldRemove(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
        refreshStats()
    }
}