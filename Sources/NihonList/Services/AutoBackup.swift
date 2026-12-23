import Foundation

/// 自动备份：每天首次保存时覆盖写入「文件」App 可见的 Documents/NihonList/Backups/NihonList-backup.json，只保留一份。
final class AutoBackup {
    static let shared = AutoBackup()

    private let lastDayKey = "autoBackup.lastDay"
    private let singleFileKey = "autoBackup.singleFile"
    private let queue = DispatchQueue(label: "com.cay.nihonlist.autobackup", qos: .utility)

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    func backupIfNeeded(data: Data, enabled: Bool) {
        guard enabled else { return }
        let today = Self.dayFormatter.string(from: Date())
        let defaults = UserDefaults.standard

        if defaults.string(forKey: lastDayKey) != today {
            defaults.set(today, forKey: lastDayKey)
            defaults.set(true, forKey: singleFileKey)
            queue.async {
                let fm = FileManager.default
                guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
                let dir = docs.appendingPathComponent("NihonList/Backups", isDirectory: true)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let backup = dir.appendingPathComponent("NihonList-backup.json")
                try? data.write(to: backup, options: .atomic)
                Self.cleanOldBackups(in: dir, keeping: backup)
            }
        } else if !defaults.bool(forKey: singleFileKey) {
            defaults.set(true, forKey: singleFileKey)
            // 旧版本留下了多份备份：立即收敛为一份，无需等到第二天。
            queue.async {
                let fm = FileManager.default
                guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
                let dir = docs.appendingPathComponent("NihonList/Backups", isDirectory: true)
                let backup = dir.appendingPathComponent("NihonList-backup.json")
                if !fm.fileExists(atPath: backup.path),
                   let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                    let old = files.filter {
                        $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("NihonList-backup")
                    }
                    let newest = old.first { $0.lastPathComponent == "NihonList-backup-latest.json" }
                        ?? old.sorted { $0.lastPathComponent > $1.lastPathComponent }.first
                    if let newest { try? fm.moveItem(at: newest, to: backup) }
                }
                Self.cleanOldBackups(in: dir, keeping: backup)
            }
        }
    }

    /// 只保留一份自动备份，清理旧版本产生的 latest / 按日期命名的文件。
    private static func cleanOldBackups(in dir: URL, keeping backup: URL) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for old in files where old.pathExtension == "json"
            && old.lastPathComponent.hasPrefix("NihonList-backup")
            && old.lastPathComponent != backup.lastPathComponent {
            try? fm.removeItem(at: old)
        }
    }
}
