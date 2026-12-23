import Foundation

/// Minimal reader for ZIP archives whose entries are stored (method 0, no compression).
/// The audio bundles are built with ZIP_STORED because MP3 is already compressed.
enum StoredZip {
    static func extract(
        archiveURL: URL,
        destination: URL,
        shouldContinue: () -> Bool,
        onEntry: (String) -> Void
    ) throws {
        let data = try Data(contentsOf: archiveURL, options: .mappedIfSafe)
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        try data.withUnsafeBytes { raw in
            func u16(_ offset: Int) -> Int {
                Int(raw[offset]) | (Int(raw[offset + 1]) << 8)
            }
            func u32(_ offset: Int) -> Int {
                Int(raw[offset])
                    | (Int(raw[offset + 1]) << 8)
                    | (Int(raw[offset + 2]) << 16)
                    | (Int(raw[offset + 3]) << 24)
            }

            guard raw.count >= 22 else { throw StoredZipError.invalidArchive }

            // End of central directory record
            let minEOCD = max(0, raw.count - 65_557)
            var eocd = -1
            var i = raw.count - 22
            while i >= minEOCD {
                if raw[i] == 0x50, raw[i + 1] == 0x4b, raw[i + 2] == 0x05, raw[i + 3] == 0x06 {
                    eocd = i
                    break
                }
                i -= 1
            }
            guard eocd >= 0 else { throw StoredZipError.invalidArchive }

            let entryCount = u16(eocd + 10)
            let centralOffset = u32(eocd + 16)
            guard centralOffset >= 0, centralOffset < raw.count else { throw StoredZipError.invalidArchive }

            var pos = centralOffset
            for _ in 0..<entryCount {
                guard pos + 46 <= raw.count,
                      raw[pos] == 0x50, raw[pos + 1] == 0x4b,
                      raw[pos + 2] == 0x01, raw[pos + 3] == 0x02 else {
                    throw StoredZipError.invalidArchive
                }
                let method = u16(pos + 10)
                let compressedSize = u32(pos + 20)
                let nameLen = u16(pos + 28)
                let extraLen = u16(pos + 30)
                let commentLen = u16(pos + 32)
                let localHeaderOffset = u32(pos + 42)

                guard pos + 46 + nameLen <= raw.count else { throw StoredZipError.invalidArchive }
                let nameData = Data(raw[pos + 46..<pos + 46 + nameLen])
                let entryName = String(data: nameData, encoding: .utf8) ?? ""
                pos += 46 + nameLen + extraLen + commentLen

                let base = (entryName as NSString).lastPathComponent
                guard !base.isEmpty, base.hasSuffix(".mp3"), !base.contains("..") else { continue }
                guard method == 0 else { continue } // stored only

                guard localHeaderOffset + 30 <= raw.count,
                      raw[localHeaderOffset] == 0x50, raw[localHeaderOffset + 1] == 0x4b,
                      raw[localHeaderOffset + 2] == 0x03, raw[localHeaderOffset + 3] == 0x04 else {
                    throw StoredZipError.invalidArchive
                }
                let localNameLen = u16(localHeaderOffset + 26)
                let localExtraLen = u16(localHeaderOffset + 28)
                let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
                guard dataStart + compressedSize <= raw.count else { throw StoredZipError.invalidArchive }

                let dest = destination.appendingPathComponent(base)
                if fm.fileExists(atPath: dest.path) { continue }
                guard shouldContinue() else { throw StoredZipError.cancelled }

                let payload = Data(raw[dataStart..<dataStart + compressedSize])
                guard isMP3(payload) else { continue }
                try payload.write(to: dest, options: .atomic)
                onEntry(base)
            }
        }
    }

    private static func isMP3(_ data: Data) -> Bool {
        data.prefix(3) == Data([0x49, 0x44, 0x33]) // ID3
            || data.prefix(2) == Data([0xFF, 0xFB]) // MPEG frame sync
            || data.prefix(2) == Data([0xFF, 0xF3])
    }
}

enum StoredZipError: Error {
    case invalidArchive
    case cancelled
}
