import Foundation
import Combine

/// 试卷批量缓存：按级别把离线做题 / 搜索要用的 `<tag>/<examId>.json.gz` 下载解压到 exam-papers。
/// 与单卷 `ExamPaperLoader` 共用同一缓存目录与文件格式，已缓存的自动跳过。
final class ExamPaperCache: ObservableObject {
    static let shared = ExamPaperCache()

    @Published private(set) var cachedCount = 0
    @Published private(set) var cachedBytes: Int64 = 0
    @Published private(set) var batchActive = false
    @Published private(set) var batchTotal = 0
    @Published private(set) var batchDone = 0
    @Published private(set) var batchFailed = 0
    @Published private(set) var batchCurrentTitle: String?
    @Published private(set) var batchID: String?

    private var batchQueue: [(examID: String, tag: String, title: String)] = []
    private var batchGeneration = 0
    private var task: URLSessionDataTask?
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        session = URLSession(configuration: config)
        refresh()
    }

    func hasLocal(examID: String) -> Bool {
        FileManager.default.fileExists(atPath: ExamPaperLoader.cachedURL(examID: examID).path)
    }

    /// 重新统计已缓存试卷数量与磁盘占用。
    func refresh() {
        let ids = ExamStore.shared.allExams.compactMap { $0.examID }
        cachedCount = ids.filter { hasLocal(examID: $0) }.count
        cachedBytes = ExamPaperLoader.cachedBytes()
    }

    /// 串行下载所选范围内尚未缓存的试卷；已缓存的自动跳过。
    func startBatch(id: String, exams: [ExamIndexEntry]) {
        cancelBatch()
        let pending = exams.filter { exam in
            guard let examID = exam.examID, !examID.isEmpty, let tag = exam.tag, !tag.isEmpty else { return false }
            return !hasLocal(examID: examID)
        }
        batchQueue = pending.compactMap { exam in
            guard let examID = exam.examID, let tag = exam.tag else { return nil }
            return (examID, tag, exam.title)
        }
        batchID = id
        batchTotal = batchQueue.count
        batchDone = 0
        batchFailed = 0
        guard !batchQueue.isEmpty else {
            batchActive = false
            batchID = nil
            batchCurrentTitle = nil
            return
        }
        batchActive = true
        batchGeneration += 1
        startNext(generation: batchGeneration)
    }

    func cancelBatch() {
        batchGeneration += 1
        batchActive = false
        batchID = nil
        batchCurrentTitle = nil
        batchQueue.removeAll()
        task?.cancel()
        task = nil
    }

    private func startNext(generation: Int) {
        guard batchActive, batchID != nil, generation == batchGeneration else { return }
        guard !batchQueue.isEmpty else {
            batchActive = false
            batchID = nil
            batchCurrentTitle = nil
            task = nil
            Task { @MainActor in SearchIndexStore.shared.invalidateExamIndex() }
            return
        }
        let item = batchQueue.removeFirst()
        batchCurrentTitle = item.title
        guard let url = URL(string: ExamPaperLoader.baseURL + "\(item.tag)/\(item.examID).json.gz") else {
            batchDone += 1
            batchFailed += 1
            startNext(generation: generation)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        let dataTask = session.dataTask(with: request) { [weak self] data, response, error in
            var ok = false
            if error == nil, let data, let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                let isGzip = data.count > 2 && data[data.startIndex] == 0x1F && data[data.startIndex + 1] == 0x8B
                if let jsonData = isGzip ? ExamPaperLoader.gunzip(data) : data,
                   let object = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                   object["671"] != nil {
                    let dest = ExamPaperLoader.cachedURL(examID: item.examID)
                    let fm = FileManager.default
                    try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    ok = (try? jsonData.write(to: dest, options: .atomic)) != nil
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.batchActive, generation == self.batchGeneration, self.batchID != nil else { return }
                self.batchDone += 1
                if !ok { self.batchFailed += 1 }
                self.refresh()
                if ok {
                    Task { @MainActor in SearchIndexStore.shared.invalidateExamIndex() }
                }
                self.startNext(generation: generation)
            }
        }
        task = dataTask
        dataTask.resume()
    }

    /// 删除指定试卷的本地缓存（按级别单独删除时使用），不影响其他级别与学习记录。
    func remove(examIDs: [String]) {
        let fm = FileManager.default
        var removed = false
        for examID in examIDs where !examID.isEmpty {
            let url = ExamPaperLoader.cachedURL(examID: examID)
            if fm.fileExists(atPath: url.path) {
                try? fm.removeItem(at: url)
                removed = true
            }
        }
        if removed {
            ExamNoteResolver.clearCache()
            Task { @MainActor in SearchIndexStore.shared.invalidateExamIndex() }
        }
        refresh()
    }

    func clearAll() {
        cancelBatch()
        ExamPaperLoader.clearCache()
        refresh()
    }
}
