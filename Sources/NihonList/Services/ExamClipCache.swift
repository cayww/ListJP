import Foundation
import Combine
import Compression

/// 逐题听力片段缓存：下载每卷的 zip 包并解压到
/// `Application Support/NihonList/exam-clips/<examID>/`，内含 `H_<id>.mp3` / `M_<id>.mp3`。
/// 与整卷音频缓存（exam-audio）独立，互不覆盖。
final class ExamClipCache: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = ExamClipCache()

    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var downloading: Set<String> = []
    @Published private(set) var failed: Set<String> = []
    @Published private(set) var cachedBytes: Int64 = 0
    @Published private(set) var batchActive = false
    @Published private(set) var batchID: String?
    @Published private(set) var batchTotal = 0
    @Published private(set) var batchDone = 0
    @Published private(set) var batchCurrentID: String?

    private var batchQueue: [(examID: String, url: URL, bytes: Int64)] = []
    private let cacheRoot: URL
    private var session: URLSession!
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private var completions: [String: [(Result<URL, Error>) -> Void]] = [:]

    private override init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let root = support.appendingPathComponent("NihonList/exam-clips", isDirectory: true)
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

    func clipDir(_ examID: String) -> URL {
        cacheRoot.appendingPathComponent(examID, isDirectory: true)
    }

    func clipURL(examID: String, file: String) -> URL? {
        let url = clipDir(examID).appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func hasLocal(_ examID: String) -> Bool {
        let d = clipDir(examID)
        guard FileManager.default.fileExists(atPath: d.path),
              let items = try? FileManager.default.contentsOfDirectory(atPath: d.path) else { return false }
        return items.contains { $0.hasSuffix(".mp3") }
    }

    func ensureLocal(examID: String, url: URL, expectedBytes: Int64 = 0, completion: @escaping (Result<URL, Error>) -> Void) {
        if hasLocal(examID) {
            completion(.success(clipDir(examID)))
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

    func startBatch(id: String, _ items: [(examID: String, url: URL, bytes: Int64)]) {
        cancelBatch()
        let pending = items.filter { !hasLocal($0.examID) }
        batchQueue = pending
        batchID = id
        batchTotal = pending.count
        batchDone = 0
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
        if let current = batchCurrentID { cancel(examID: current) }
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
        ensureLocal(examID: item.examID, url: item.url, expectedBytes: item.bytes) { [weak self] _ in
            guard let self else { return }
            self.batchDone += 1
            self.batchCurrentID = nil
            self.startNextBatchItem()
        }
    }

    func remove(examID: String) {
        cancel(examID: examID)
        try? FileManager.default.removeItem(at: clipDir(examID))
        refreshCachedBytes()
    }

    /// 批量删除指定试卷的逐题听力片段缓存，避免逐条刷新状态。
    func remove(examIDs: [String]) {
        let fm = FileManager.default
        for examID in examIDs where !examID.isEmpty {
            cancel(examID: examID)
            let dir = clipDir(examID)
            if fm.fileExists(atPath: dir.path) {
                try? fm.removeItem(at: dir)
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
            for item in items { try? FileManager.default.removeItem(at: item) }
        }
        failed.removeAll()
        refreshCachedBytes()
    }

    private func finish(examID: String, result: Result<URL, Error>) {
        let callbacks = completions.removeValue(forKey: examID) ?? []
        downloading.remove(examID)
        progress[examID] = nil
        switch result {
        case .success: failed.remove(examID)
        case .failure: failed.insert(examID)
        }
        refreshCachedBytes()
        for callback in callbacks { callback(result) }
    }

    func refreshCachedBytes() {
        let fm = FileManager.default
        var total: Int64 = 0
        if let dirs = try? fm.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil) {
            for dir in dirs {
                if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
                    for item in items {
                        if let v = try? item.resourceValues(forKeys: [.fileSizeKey]), let size = v.fileSize {
                            total += Int64(size)
                        }
                    }
                }
            }
        }
        cachedBytes = total
    }

    /// 解压 zip 到 exam-clips/<examID>/；校验内部至少有一个 mp3。
    private func extractZip(_ location: URL, examID: String) -> Result<URL, Error> {
        let fm = FileManager.default
        let dest = clipDir(examID)
        guard let data = try? Data(contentsOf: location),
              data.count >= 4, data[data.startIndex] == 0x50, data[data.startIndex + 1] == 0x4B else {
            return .failure(Self.makeError("片段包数据异常"))
        }
        let ns = data as NSData
        guard let zip = ZipArchive(data: ns) else {
            return .failure(Self.makeError("片段包无法解析"))
        }
        try? fm.removeItem(at: dest)
        do {
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            try zip.extract(to: dest)
            let items = try fm.contentsOfDirectory(atPath: dest.path)
            guard items.contains(where: { $0.hasSuffix(".mp3") }) else {
                return .failure(Self.makeError("片段包为空"))
            }
            return .success(dest)
        } catch {
            return .failure(error)
        }
    }

    private static func makeError(_ message: String) -> NSError {
        NSError(domain: "NihonList.ExamClipCache", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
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

    // MARK: - URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let meta = Self.decodeTask(downloadTask.taskDescription) else { return }
        let examID = meta.examID
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : meta.expectedBytes
        let value: Double = expected > 0 ? min(1.0, Double(totalBytesWritten) / Double(expected)) : 0
        DispatchQueue.main.async { [weak self] in
            guard let self, self.downloading.contains(examID) else { return }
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
        let result = extractZip(location, examID: examID)
        DispatchQueue.main.async { [weak self] in
            self?.finish(examID: examID, result: result)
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
            if let error { self.finish(examID: examID, result: .failure(error)) }
            else { self.finish(examID: examID, result: .failure(Self.makeError("下载未完成"))) }
        }
    }
}

// MARK: - 轻量 ZIP 解压（store 模式，zip 由 build_clip_packs.py 以 ZIP_STORED 生成）

private final class ZipArchive {
    private let data: Data
    init?(data: NSData) {
        self.data = data as Data
    }

    func extract(to dir: URL) throws {
        let bytes = [UInt8](data)
        var offset = 0
        // 遍历本地文件头 0x04034b50，zip 无目录项、无数据描述符
        while offset + 30 <= bytes.count {
            let sig = UInt32(bytes[offset]) | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16) | (UInt32(bytes[offset + 3]) << 24)
            if sig == 0x06054b50 { break } // EOCD
            guard sig == 0x04034b50 else { throw ZipError.badHeader }
            let method = UInt16(bytes[offset + 8]) | (UInt16(bytes[offset + 9]) << 8)
            let compSize = UInt32(bytes[offset + 18]) | (UInt32(bytes[offset + 19]) << 8)
                | (UInt32(bytes[offset + 20]) << 16) | (UInt32(bytes[offset + 21]) << 24)
            let nameLen = Int(UInt16(bytes[offset + 26]) | (UInt16(bytes[offset + 27]) << 8))
            let extraLen = Int(UInt16(bytes[offset + 28]) | (UInt16(bytes[offset + 29]) << 8))
            let nameStart = offset + 30
            guard nameStart + nameLen + extraLen <= bytes.count else { throw ZipError.truncated }
            let name = String(bytes: bytes[nameStart..<(nameStart + nameLen)], encoding: .utf8) ?? ""
            let dataStart = nameStart + nameLen + extraLen
            let dataEnd = dataStart + Int(compSize)
            guard dataEnd <= bytes.count else { throw ZipError.truncated }
            let fileData = Data(bytes[dataStart..<dataEnd])
            if !name.isEmpty, !name.hasSuffix("/") {
                let safeName = (name as NSString).lastPathComponent
                let dest = dir.appendingPathComponent(safeName)
                if method == 0 {
                    try fileData.write(to: dest)
                } else {
                    guard let out = Self.inflate(fileData, expected: Int(compSize) * 4 + 1024) else {
                        throw ZipError.inflateFailed
                    }
                    try out.write(to: dest)
                }
            }
            offset = dataEnd
        }
    }

    private static func inflate(_ data: Data, expected: Int) -> Data? {
        let capacity = max(expected, 1024)
        var output = Data(count: capacity)
        let written: Int = output.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                guard let d = dst.bindMemory(to: UInt8.self).baseAddress,
                      let s = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(d, capacity, s, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        return written > 0 ? Data(output.prefix(written)) : nil
    }

    private enum ZipError: Error {
        case badHeader, truncated, inflateFailed
    }
}
