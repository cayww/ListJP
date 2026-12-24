import SwiftUI

/// 设置 → 真题与听力：按级别下载离线试卷与听力，查看缓存占用并清理。
struct ExamSettingsView: View {
    @ObservedObject private var paperCache = ExamPaperCache.shared
    @ObservedObject private var audioCache = ExamAudioCache.shared
    @ObservedObject private var clipCache = ExamClipCache.shared
    @ObservedObject private var progress = ExamProgressStore.shared
    @EnvironmentObject private var store: AppStore
    /// 离线下载的级别选择，独立于真题首页的级别筛选。
    @AppStorage("examPreloadSelectedLevel") private var selectedLevel: String = "N1"

    private let levels = ["N5", "N4", "N3", "N2", "N1"]

    private var allExams: [ExamIndexEntry] { ExamStore.shared.allExams }

    private var paperBatchID: String { "paper-\(selectedLevel)" }
    private var audioBatchID: String { "audio-\(selectedLevel)" }

    private var selectedExams: [ExamIndexEntry] {
        ExamStore.shared.exams(level: selectedLevel).filter { !($0.examID ?? "").isEmpty }
    }

    private var audioItems: [(examID: String, url: URL, bytes: Int64)] {
        selectedExams.compactMap { exam in
            guard let id = exam.examID,
                  let entry = ExamStore.shared.audio(for: exam),
                  let url = URL(string: entry.url) else { return nil }
            return (id, url, Int64(entry.bytes ?? 0))
        }
    }

    private var audioDownloadedCount: Int {
        allExams.filter { exam in
            guard let id = exam.examID, ExamStore.shared.audio(for: exam) != nil else { return false }
            return audioCache.hasLocal(id)
        }.count
    }

    private var audioTotalCount: Int {
        allExams.filter { ExamStore.shared.audio(for: $0) != nil }.count
    }

    private var clipCachedCount: Int {
        allExams.filter { exam in
            guard let id = exam.examID else { return false }
            return clipCache.hasLocal(id)
        }.count
    }

    var body: some View {
        Form {
            Section("离线下载") {
                Picker("级别", selection: $selectedLevel) {
                    ForEach(levels, id: \.self) { level in
                        Text(level).tag(level)
                    }
                }
                .pickerStyle(.segmented)

                paperDownloadRow
                audioDownloadRow
            }

            Section("存储") {
                SettingsInfoRow(
                    title: "试卷缓存",
                    value: "\(paperCache.cachedCount) / \(allExams.count) 套 · \(byteText(paperCache.cachedBytes))"
                )
                SettingsInfoRow(
                    title: "听力音频",
                    value: "\(audioDownloadedCount) / \(audioTotalCount) 套 · \(byteText(audioCache.cachedBytes))"
                )
                SettingsInfoRow(
                    title: "逐题片段",
                    value: "\(clipCachedCount) 套 · \(byteText(clipCache.cachedBytes))"
                )
                SettingsInfoRow(title: "答题记录", value: "\(progress.totalAnswered) 题")
            }

            Section("清除") {
                Button("清除试卷缓存", role: .destructive) {
                    paperCache.clearAll()
                }
                .disabled(paperCache.cachedBytes == 0)

                Button("清除听力缓存", role: .destructive) {
                    audioCache.clearAll()
                    clipCache.clearAll()
                }
                .disabled(audioCache.cachedBytes == 0 && clipCache.cachedBytes == 0)

                Button("清除答题记录", role: .destructive) {
                    progress.resetAll()
                }
                .disabled(progress.totalAnswered == 0)

                Button("清空错题本与收藏本", role: .destructive) {
                    store.clearWrongBook()
                }
                .disabled(store.wrongBookEntries().isEmpty)
            }
        }
        .navigationTitle("真题与听力")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            paperCache.refresh()
        }
    }

    // MARK: - 离线下载行

    private var paperDownloadRow: some View {
        let exams = selectedExams
        let cached = exams.filter { paperCache.hasLocal(examID: $0.examID ?? "") }.count
        let active = paperCache.batchActive && paperCache.batchID == paperBatchID
        let completed = !exams.isEmpty && cached == exams.count
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("试卷")
                    .font(.system(size: 17))
                    .foregroundColor(.primary)
                Text(active
                     ? "正在下载 \(min(paperCache.batchDone + 1, paperCache.batchTotal)) / \(paperCache.batchTotal) 套"
                     : (exams.isEmpty ? "本级暂无试卷" : "共 \(exams.count) 套 · 已缓存 \(cached) 套"))
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if active {
                let fraction = paperCache.batchTotal > 0
                    ? min(1, Double(paperCache.batchDone) / Double(paperCache.batchTotal))
                    : 0
                HStack(spacing: 8) {
                    ProgressView(value: fraction)
                        .frame(width: 44)
                        .tint(.brandAccent)
                    Button("取消") {
                        paperCache.cancelBatch()
                    }
                    .font(.system(size: 15))
                    .buttonStyle(.bordered)
                }
            } else if completed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.doneGreen)
            } else {
                Button("下载") {
                    paperCache.startBatch(id: paperBatchID, exams: exams)
                }
                .font(.system(size: 15, weight: .medium))
                .buttonStyle(.bordered)
                .tint(.brandAccent)
                .disabled(exams.isEmpty)
            }
        }
        .contentShape(Rectangle())
    }

    private var audioDownloadRow: some View {
        let items = audioItems
        let downloaded = items.filter { audioCache.hasLocal($0.examID) }.count
        let totalBytes = items.reduce(Int64(0)) { $0 + $1.bytes }
        let active = audioCache.batchActive && audioCache.batchID == audioBatchID
        let completed = !items.isEmpty && downloaded == items.count
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("听力音频")
                    .font(.system(size: 17))
                    .foregroundColor(.primary)
                Text(active
                     ? "正在下载 \(min(audioCache.batchDone + 1, audioCache.batchTotal)) / \(audioCache.batchTotal) 套"
                     : (items.isEmpty ? "本级暂无听力音频" : "共 \(items.count) 套 · 已下载 \(downloaded) 套 · \(byteText(totalBytes))"))
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if active {
                let current = audioCache.batchCurrentID.flatMap { audioCache.progress[$0] } ?? 0
                let fraction = audioCache.batchTotal > 0
                    ? min(1, (Double(audioCache.batchDone) + current) / Double(audioCache.batchTotal))
                    : 0
                HStack(spacing: 8) {
                    ProgressView(value: fraction)
                        .frame(width: 44)
                        .tint(.brandAccent)
                    Button("取消") {
                        audioCache.cancelBatch()
                    }
                    .font(.system(size: 15))
                    .buttonStyle(.bordered)
                }
            } else if completed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.doneGreen)
            } else {
                Button("下载") {
                    audioCache.startBatch(id: audioBatchID, items)
                }
                .font(.system(size: 15, weight: .medium))
                .buttonStyle(.bordered)
                .tint(.brandAccent)
                .disabled(items.isEmpty)
            }
        }
        .contentShape(Rectangle())
    }

    private func byteText(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 MB" }
        let mb = Double(bytes) / 1_048_576
        if mb >= 1024 {
            return String(format: "%.1f GB", mb / 1024)
        }
        return String(format: "%.1f MB", mb)
    }
}
