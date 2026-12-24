import Foundation
import Combine
import CryptoKit

/// 例句 / 语法句型音频缓存。
/// 通过 App 内置的 `example_audio_map.json`（例句文本 → R2 相对路径）定位音频，
/// 命中则下载并缓存到本地，未命中由调用方回退系统 TTS。
final class ExampleAudioCache: ObservableObject {
    static let shared = ExampleAudioCache()

    @Published private(set) var cachedCount = 0
    @Published private(set) var cachedBytes: Int64 = 0

    private let cacheRoot: URL
    private let map: [String: String]
    private let session: URLSession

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

    /// 用文本 SHA256 作为本地缓存文件名，避免长句或特殊字符影响路径。
    private func localURL(for text: String) -> URL {
        let digest = SHA256.hash(data: Data(text.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return cacheRoot.appendingPathComponent(name + ".mp3")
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
            return
        }
        var count = 0
        var total: Int64 = 0
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "mp3" {
            count += 1
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        cachedCount = count
        cachedBytes = total
    }

    func clearCache() {
        try? FileManager.default.removeItem(at: cacheRoot)
        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        refreshStats()
    }
}
