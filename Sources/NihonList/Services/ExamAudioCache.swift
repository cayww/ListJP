import Foundation
import Combine

/// 真题听力音频的按需下载与本地缓存：
/// 音频以 R2 公共域名直链提供，下载后保存在
/// `Application Support/NihonList/exam-audio/<examId>.mp3`，之后可离线播放。
final class ExamAudioCache: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = ExamAudioCache()

    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var downloading: Set<String> = []
    @Published private(set) var failed: Set<String> = []
    @Published private(set) var cachedBytes: Int64 = 0
    @Published private(set) var batchActive = false
    @Published private(set) var batchTotal = 0
    @Published private(set) var batchDone = 0
    @Published private(set) var batchFailed = 0
    @Published private(set) var batchCurrentID: String?
    @Published private(set) var batchID: String?

    private var batchQueue: [(examID: String, url: URL, bytes: Int64)] = []

    private let cacheRoot: URL
    private var session: URLSession!
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private var completions: [String: [(Result<URL, Error>) -> Void]] = [:]

    private override init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let root = support.appendingPathComponent("NihonList/exam-audio", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        cacheRoot = root
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        refreshCachedBytes()
    }

    // MARK: - 查询

    func localURL(for examID: String) -> URL? {
        let url = cacheRoot.appendingPathComponent("\(examID).mp3")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func hasLocal(_ examID: String) -> Bool {
        localURL(for: examID) != nil
    }

    // MARK: - 下载

    /// 确保本地已有音频：已缓存直接回调成功；下载中则追加回调；否则开始下载。
    /// 回调都在主线程执行。
    func ensureLocal(examID: String, url: URL, expectedBytes: Int64 = 0, completion: @escaping (Result<URL, Error>) -> Void) {
        if let local = localURL(for: examID) {
            completion(.success(local))
            return
        }
        if downloading.contains(examID) {
            completions[examID, default: []].append(completion)
            return
        }
        failed.remove(examID)
        downloading.insert(examID)
        progress[examID] = 0
        completions[examID] = [completion]
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: request)
        // examID 与预期字节数随任务携带（taskDescription 创建后不可变、可跨线程安全读取），
        // 避免 URLSession 代理队列与主线程共享字典造成的数据竞争。
        task.taskDescription = Self.encodeTask(examID: examID, expectedBytes: expectedBytes)
        tasks[examID] = task
        task.resume()
    }

    func cancel(examID: String) {
        tasks[examID]?.cancel()
        tasks[examID] = nil
        if downloading.contains(examID) {
            finish(examID: examID, result: .failure(Self.makeError("已取消下载")))
        }
    }

    // MARK: - 批量预下载

    /// 串行预下载多套听力（已缓存的自动跳过），避免同时开太多请求。
    func startBatch(id: String, _ items: [(examID: String, url: URL, bytes: Int64)]) {
        cancelBatch()
        let pending = items.filter { !hasLocal($0.examID) }
        batchQueue = pending
        batchID = id
        batchTotal = pending.count
        batchDone = 0
        batchFailed = 0
        guard !pending.isEmpty else {
            batchActive = false
            batchID = nil
            batchCurrentID = nil
            return
        }
        batchActive = true
        startNextBatchItem()
    }

    func cancelBatch() {
        batchActive = false
        batchID = nil
        batchQueue.removeAll()
        if let current = batchCurrentID {
            cancel(examID: current)
        }
        batchCurrentID = nil
    }

    private func startNextBatchItem() {
        guard batchActive else { return }
        guard !batchQueue.isEmpty else {
            batchActive = false
            batchID = nil
            batchCurrentID = nil
            return
        }
        let item = batchQueue.removeFirst()
        batchCurrentID = item.examID
        ensureLocal(examID: item.examID, url: item.url, expectedBytes: item.bytes) { [weak self] result in
            guard let self else { return }
            self.batchDone += 1
            if case .failure = result { self.batchFailed += 1 }
            self.batchCurrentID = nil
            self.startNextBatchItem()
        }
    }

    func remove(examID: String) {
        cancel(examID: examID)
        let url = cacheRoot.appendingPathComponent("\(examID).mp3")
        try? FileManager.default.removeItem(at: url)
        refreshCachedBytes()
    }

    /// 批量删除指定试卷的整套听力缓存，避免逐条刷新状态。
    func remove(examIDs: [String]) {
        let fm = FileManager.default
        for examID in examIDs where !examID.isEmpty {
            cancel(examID: examID)
            let url = cacheRoot.appendingPathComponent("\(examID).mp3")
            if fm.fileExists(atPath: url.path) {
                try? fm.removeItem(at: url)
            }
        }
        refreshCachedBytes()
    }

    func clearAll() {
        for (_, task) in tasks { task.cancel() }
        tasks.removeAll()
        for examID in Array(completions.keys) {
            finish(examID: examID, result: .failure(Self.makeError("已清除缓存")))
        }
        if let items = try? FileManager.default.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil) {
            for item in items {
                try? FileManager.default.removeItem(at: item)
            }
        }
        failed.removeAll()
        refreshCachedBytes()
    }

    // MARK: - 内部

    private func finish(examID: String, result: Result<URL, Error>) {
        let callbacks = completions.removeValue(forKey: examID) ?? []
        downloading.remove(examID)
        progress[examID] = nil
        switch result {
        case .success:
            failed.remove(examID)
        case .failure:
            failed.insert(examID)
        }
        refreshCachedBytes()
        for callback in callbacks {
            callback(result)
        }
    }

    func refreshCachedBytes() {
        let fm = FileManager.default
        var total: Int64 = 0
        if let items = try? fm.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: [.fileSizeKey]) {
            for item in items {
                if let values = try? item.resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize {
                    total += Int64(size)
                }
            }
        }
        cachedBytes = total
    }

    private static func makeError(_ message: String) -> NSError {
        NSError(domain: "NihonList.ExamAudioCache", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private static func encodeTask(examID: String, expectedBytes: Int64) -> String {
        "\(examID)\t\(expectedBytes)"
    }

    private static func decodeTask(_ description: String?) -> (examID: String, expectedBytes: Int64)? {
        guard let description, let sep = description.lastIndex(of: "\t") else { return nil }
        let examID = String(description[..<sep])
        let expected = Int64(description[description.index(after: sep)...]) ?? 0
        return examID.isEmpty ? nil : (examID, expected)
    }

    private static func isMP3Header(_ data: Data) -> Bool {
        guard data.count >= 2 else { return false }
        let bytes = [UInt8](data.prefix(4))
        if bytes.count >= 3, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 { return true }
        return bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let meta = Self.decodeTask(downloadTask.taskDescription) else { return }
        let examID = meta.examID
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : meta.expectedBytes
        let value: Double = expected > 0 ? min(1.0, Double(totalBytesWritten) / Double(expected)) : 0
        DispatchQueue.main.async { [weak self] in
            guard let self, self.downloading.contains(examID) else { return }
            // 每 1% 才发布一次，避免下载时高频刷新观察它的页面。
            let previous = self.progress[examID] ?? 0
            guard value >= 1 || abs(value - previous) >= 0.01 else { return }
            self.progress[examID] = value
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let meta = Self.decodeTask(downloadTask.taskDescription) else { return }
        let examID = meta.examID
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            DispatchQueue.main.async { [weak self] in
                self?.finish(examID: examID, result: .failure(Self.makeError("下载失败（HTTP \(status)）")))
            }
            return
        }
        let fm = FileManager.default
        let dest = cacheRoot.appendingPathComponent("\(examID).mp3")
        var valid = false
        if let handle = try? FileHandle(forReadingFrom: location) {
            let head = (try? handle.read(upToCount: 4)) ?? Data()
            try? handle.close()
            valid = Self.isMP3Header(head)
        }
        guard valid else {
            DispatchQueue.main.async { [weak self] in
                self?.finish(examID: examID, result: .failure(Self.makeError("音频数据异常")))
            }
            return
        }
        do {
            try? fm.removeItem(at: dest)
            try fm.moveItem(at: location, to: dest)
            DispatchQueue.main.async { [weak self] in
                self?.finish(examID: examID, result: .success(dest))
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.finish(examID: examID, result: .failure(error))
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let meta = Self.decodeTask(task.taskDescription) else { return }
        let examID = meta.examID
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.tasks[examID]?.taskIdentifier == task.taskIdentifier {
                self.tasks[examID] = nil
            }
            guard self.completions[examID] != nil else { return }
            if let error {
                self.finish(examID: examID, result: .failure(error))
            } else {
                self.finish(examID: examID, result: .failure(Self.makeError("下载未完成")))
            }
        }
    }
}
