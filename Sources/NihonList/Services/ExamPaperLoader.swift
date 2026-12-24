import Foundation
import Compression
import Combine

/// 试卷加载器：按需从 Gitee raw 下载 `<tag>/<examId>.json.gz`，解压后缓存到
/// `Application Support/NihonList/exam-papers/<examId>.json`。
final class ExamPaperLoader: ObservableObject {
    @Published private(set) var paper: ExamPaper?
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?

    private var loadedExamID: String?
    private var task: URLSessionDataTask?

    static let baseURL = "https://gitee.com/ireinasuki/listjp-exam-papers/raw/master/"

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

        let cached = Self.cachedURL(examID: examID)
        if let data = try? Data(contentsOf: cached),
           let decoded = try? JSONDecoder().decode(ExamPaper.self, from: data) {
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
        task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                DispatchQueue.main.async { self.fail("加载失败：\(error.localizedDescription)") }
                return
            }
            guard let data, let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                DispatchQueue.main.async { self.fail("加载失败，请检查网络后重试") }
                return
            }
            let isGzip = data.count > 2 && data[data.startIndex] == 0x1F && data[data.startIndex + 1] == 0x8B
            let jsonData: Data? = isGzip ? Self.gunzip(data) : data
            guard let jsonData, let decoded = try? JSONDecoder().decode(ExamPaper.self, from: jsonData) else {
                DispatchQueue.main.async { self.fail("试卷解析失败") }
                return
            }
            let fm = FileManager.default
            try? fm.createDirectory(at: cached.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? jsonData.write(to: cached, options: .atomic)
            DispatchQueue.main.async {
                self.paper = decoded
                self.isLoading = false
                self.errorText = nil
                // 新试卷落盘后让搜索/阅读索引重新构建
                Task { @MainActor in SearchIndexStore.shared.invalidateExamIndex() }
            }
        }
        task?.resume()
    }

    private func fail(_ message: String) {
        isLoading = false
        errorText = message
        loadedExamID = nil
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
