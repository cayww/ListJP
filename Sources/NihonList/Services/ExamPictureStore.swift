import Foundation
import SwiftUI
import Combine
import CryptoKit

/// 真题试卷配图缓存。
/// 通过 App 内置的 `exam_picture_map.json`（归一化 imageId 的 SHA256 → R2 相对路径）定位配图，
/// 命中后下载并缓存到 `Application Support/NihonList/exam-pictures`，供离线查看。
final class ExamPictureStore: ObservableObject {
    static let shared = ExamPictureStore()

    @Published private(set) var cachedCount = 0
    @Published private(set) var cachedBytes: Int64 = 0

    private let map: [String: String]
    private let cacheRoot: URL
    private let memory = NSCache<NSString, UIImage>()
    private let session: URLSession

    /// 与映射表生成规则一致：取去来源前缀后的相对路径，再做 SHA256。
    private static func lookupKey(for imageId: String) -> String {
        let normalized: String
        if imageId.hasPrefix("exams/picture/") {
            normalized = imageId
        } else if let slash = imageId.firstIndex(of: "/") {
            normalized = String(imageId[imageId.index(after: slash)...])
        } else {
            normalized = imageId
        }
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        cacheRoot = support.appendingPathComponent("NihonList/exam-pictures", isDirectory: true)
        try? fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        memory.countLimit = 80

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        session = URLSession(configuration: config)

        if let url = Bundle.module.url(forResource: "exam_picture_map", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            map = decoded
        } else {
            map = [:]
        }
        refreshStats()
    }

    func hasPicture(for imageId: String) -> Bool {
        !imageId.isEmpty && map[Self.lookupKey(for: imageId)] != nil
    }

    /// 取配图：内存 → 磁盘 → R2。任一环节失败返回 nil。
    func image(for imageId: String) async -> UIImage? {
        guard !imageId.isEmpty, let relative = map[Self.lookupKey(for: imageId)],
              let url = URL(string: ResourceHost.audio(relative)) else { return nil }

        let key = relative as NSString
        if let cached = memory.object(forKey: key) { return cached }

        let dest = cacheRoot.appendingPathComponent((relative as NSString).lastPathComponent)
        if let data = try? Data(contentsOf: dest), let img = UIImage(data: data) {
            memory.setObject(img, forKey: key)
            return img
        }

        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  Self.isImageData(data), let img = UIImage(data: data) else { return nil }
            try? data.write(to: dest, options: .atomic)
            memory.setObject(img, forKey: key)
            DispatchQueue.main.async { [weak self] in self?.refreshStats() }
            return img
        } catch {
            return nil
        }
    }

    // MARK: - 缓存统计与清理

    func refreshStats() {
        guard let enumerator = FileManager.default.enumerator(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            cachedCount = 0
            cachedBytes = 0
            return
        }
        var count = 0
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let ext = url.pathExtension.lowercased()
            guard ["jpg", "jpeg", "png", "webp", "gif"].contains(ext) else { continue }
            count += 1
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        cachedCount = count
        cachedBytes = total
    }

    func clearCache() {
        let fm = FileManager.default
        try? fm.removeItem(at: cacheRoot)
        try? fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        memory.removeAllObjects()
        refreshStats()
    }

    private static func isImageData(_ data: Data) -> Bool {
        let p = Data(data.prefix(8))
        return p.starts(with: Data([0xFF, 0xD8, 0xFF]))                    // JPEG
            || p.starts(with: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) // PNG
            || p.starts(with: Data([0x52, 0x49, 0x46, 0x46]))              // WEBP
            || p.starts(with: Data([0x47, 0x49, 0x46, 0x38]))              // GIF
    }
}
