import Foundation

/// 自动备份：每天首次保存时覆盖写入「文件」App 可见的 Documents/NihonList/Backups/NihonList-backup.json，只保留一份。
final class AutoBackup {
    static let shared = AutoBackup()

    private let lastDayKey = "autoBackup.lastDay"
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
            queue.async {
                let fm = FileManager.default
                guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
                let dir = docs.appendingPathComponent("NihonList/Backups", isDirectory: true)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let backup = dir.appendingPathComponent("NihonList-backup.json")
                try? data.write(to: backup, options: .atomic)
            }
        }
    }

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
