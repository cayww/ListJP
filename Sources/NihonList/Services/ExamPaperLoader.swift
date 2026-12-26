import Foundation
import Compression
import Combine

/// 试卷加载器：按需从 R2 下载 `exams/<examId>.json.gz`，解压后缓存到
/// `Application Support/NihonList/exam-papers/<examId>.json`。
final class ExamPaperLoader: ObservableObject {
    @Published private(set) var paper: ExamPaper?
    /// 每次装入新试卷实例递增，供行模型缓存判断是否需要丢弃旧行。
    private(set) var paperVersion = 0
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?
    /// 下载进度 0...1；服务端未返回长度时为 0，页面会显示不确定进度条。
    @Published private(set) var progress: Double = 0

    private var loadedExamID: String?
    private var task: URLSessionDataTask?
    private var downloadSession: URLSession?
    private var downloadDelegate: PaperDownloadDelegate?

    static let baseURL = ResourceHost.exams

    private static let papersRoot: URL = {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        return support.appendingPathComponent("NihonList/exam-papers", isDirectory: true)
    }()

    static func cachedURL(examID: String) -> URL {
        papersRoot.appendingPathComponent("\(examID).json")
    }

    static func cachedBytes() -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        if let items = try? fm.contentsOfDirectory(at: papersRoot, includingPropertiesForKeys: [.fileSizeKey]) {
            for item in items {
                if let values = try? item.resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize {
                    total += Int64(size)
                }
            }
        }
        return total
    }

    static func clearCache() {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: papersRoot, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
        ExamNoteResolver.clearCache()
        Task { @MainActor in SearchIndexStore.shared.invalidateExamIndex() }
    }

    func load(exam: ExamIndexEntry) {
        guard let tag = exam.tag, let examID = exam.examID, !examID.isEmpty else {
            errorText = "试卷信息不完整"
            return
        }
        if loadedExamID == examID, paper != nil || isLoading { return }
        loadedExamID = examID
        isLoading = true
        errorText = nil
        paper = nil
        progress = 0

        let cached = Self.cachedURL(examID: examID)
        if let data = try? Data(contentsOf: cached),
           let decoded = try? JSONDecoder().decode(ExamPaper.self, from: data) {
            paperVersion += 1
            paper = decoded
            isLoading = false
            return
        }

        guard let url = URL(string: Self.baseURL + "\(tag)/\(examID).json.gz") else {
            fail("链接无效")
            return
        }
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let delegate = PaperDownloadDelegate()
        delegate.onProgress = { [weak self] value in
            guard let self, self.isLoading else { return }
            // 每 1% 刷新一次，避免 ProgressView 高频重绘。
            guard value >= 1 || abs(value - self.progress) >= 0.01 else { return }
            self.progress = value
        }
        delegate.onComplete = { [weak self] data, response, error in
            self?.handleDownload(data: data, response: response, error: error, cached: cached)
        }

        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        downloadDelegate = delegate
        downloadSession = session
        task = session.dataTask(with: request)
        task?.resume()
    }

    private func handleDownload(data: Data?, response: URLResponse?, error: Error?, cached: URL) {
        if let error {
            DispatchQueue.main.async { [weak self] in
                self?.fail("加载失败：\(error.localizedDescription)")
            }
            return
        }
        guard let data, let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            DispatchQueue.main.async { [weak self] in
                self?.fail("加载失败，请检查网络后重试")
            }
            return
        }
        let isGzip = data.count > 2 && data[data.startIndex] == 0x1F && data[data.startIndex + 1] == 0x8B
        let jsonData: Data? = isGzip ? Self.gunzip(data) : data
        guard let jsonData, let decoded = try? JSONDecoder().decode(ExamPaper.self, from: jsonData) else {
            DispatchQueue.main.async { [weak self] in
                self?.fail("试卷解析失败")
            }
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: cached.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? jsonData.write(to: cached, options: .atomic)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.progress = 1
            self.paperVersion += 1
            self.paper = decoded
            self.isLoading = false
            self.errorText = nil
            self.cleanupDownload()
            // 新试卷落盘后让搜索/阅读索引重新构建
            Task { @MainActor in SearchIndexStore.shared.invalidateExamIndex() }
        }
    }

    private func cleanupDownload() {
        downloadSession?.finishTasksAndInvalidate()
        downloadSession = nil
        downloadDelegate = nil
        task = nil
    }

    private func fail(_ message: String) {
        isLoading = false
        errorText = message
        loadedExamID = nil
        progress = 0
        cleanupDownload()
    }

    /// 解 gzip 容器（RFC 1952）：去掉头部与 8 字节尾部，再用 COMPRESSION_ZLIB（raw DEFLATE）解压。
    static func gunzip(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count > 18, bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 0x08 else { return nil }
        let flags = bytes[3]
        var idx = 10
        if flags & 0x04 != 0 { // FEXTRA
            guard idx + 2 <= bytes.count else { return nil }
            let xlen = Int(bytes[idx]) | (Int(bytes[idx + 1]) << 8)
            idx += 2 + xlen
        }
        if flags & 0x08 != 0 { // FNAME
            while idx < bytes.count && bytes[idx] != 0 { idx += 1 }
            idx += 1
        }
        if flags & 0x10 != 0 { // FCOMMENT
            while idx < bytes.count && bytes[idx] != 0 { idx += 1 }
            idx += 1
        }
        if flags & 0x02 != 0 { idx += 2 } // FHCRC
        let trailerStart = bytes.count - 8
        guard idx < trailerStart else { return nil }
        // gzip 尾部 8 字节：前 4 字节是 CRC-32，后 4 字节才是 ISIZE（解压后大小，mod 2^32）。
        let isizeOffset = bytes.count - 4
        let isize = UInt32(bytes[isizeOffset])
            | (UInt32(bytes[isizeOffset + 1]) << 8)
            | (UInt32(bytes[isizeOffset + 2]) << 16)
            | (UInt32(bytes[isizeOffset + 3]) << 24)
        let expected = Int(isize)
        guard expected > 0 else { return nil }
        let deflated = data.subdata(in: idx..<trailerStart)
        // 以 ISIZE 为参考分配缓冲，但按实际解压长度返回，避免 ISIZE 偏差或头部额外字节导致误判。
        let capacity = max(expected, deflated.count * 4, 1024 * 1024)
        var output = Data(count: capacity)
        let written: Int = output.withUnsafeMutableBytes { dst in
            deflated.withUnsafeBytes { src in
                guard let dstPtr = dst.bindMemory(to: UInt8.self).baseAddress,
                      let srcPtr = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dstPtr, capacity, srcPtr, deflated.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Data(output.prefix(written))
    }
}

/// 收集试卷响应并提供下载进度；完成回调在 URLSession 的串行队列上执行。
private final class PaperDownloadDelegate: NSObject, URLSessionDataDelegate {
    var onProgress: ((Double) -> Void)?
    var onComplete: ((Data?, URLResponse?, Error?) -> Void)?

    private var expectedBytes: Int64 = 0
    private var receivedBytes: Int64 = 0
    private var buffer = Data()

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        expectedBytes = response.expectedContentLength
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        buffer.append(data)
        receivedBytes += Int64(data.count)
        guard expectedBytes > 0 else { return }
        let value = min(1, Double(receivedBytes) / Double(expectedBytes))
        DispatchQueue.main.async { [weak self] in
            self?.onProgress?(value)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let data = error == nil ? buffer : nil
        let response = task.response
        buffer = Data()
        expectedBytes = 0
        receivedBytes = 0
        onComplete?(data, response, error)
    }
}