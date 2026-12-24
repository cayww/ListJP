import SwiftUI

/// 真题与听力设置：展示资源与缓存占用，支持清除已下载听力、试卷缓存与答题记录。
struct ExamSettingsView: View {
    @ObservedObject private var audioCache = ExamAudioCache.shared
    @ObservedObject private var clipCache = ExamClipCache.shared
    @ObservedObject private var progress = ExamProgressStore.shared
    @EnvironmentObject private var store: AppStore
    @State private var paperBytes: Int64 = ExamPaperLoader.cachedBytes()
    @AppStorage("examSelectedLevel") private var selectedLevel: String = "N1"

    private let levels = ["N5", "N4", "N3", "N2", "N1"]

    var body: some View {
        Form {
            audioPreloadSection

            Section("资源") {
                SettingsInfoRow(title: "试卷", value: "\(ExamStore.shared.allExams.count) 套")
                SettingsInfoRow(title: "听力音频", value: "\(ExamStore.shared.audioIndex.count) 个")
                SettingsInfoRow(title: "已下载听力", value: byteText(audioCache.cachedBytes))
                SettingsInfoRow(title: "已下载逐题片段", value: byteText(clipCache.cachedBytes))
                SettingsInfoRow(title: "已缓存试卷", value: byteText(paperBytes))
                SettingsInfoRow(title: "已答题目", value: "\(progress.totalAnswered) 题")
            }
            Section("清除") {
                Button("清除已下载的听力音频", role: .destructive) {
                    audioCache.clearAll()
                }
                .disabled(audioCache.cachedBytes == 0)
                Button("清除已下载的逐题片段", role: .destructive) {
                    clipCache.clearAll()
                }
                .disabled(clipCache.cachedBytes == 0)
                Button("清除已缓存试卷", role: .destructive) {
                    ExamPaperLoader.clearCache()
                    paperBytes = ExamPaperLoader.cachedBytes()
                }
                .disabled(paperBytes == 0)
                Button("清除答题记录", role: .destructive) {
                    progress.resetAll()
                }
                .disabled(progress.totalAnswered == 0)
                Button("清空错题本与收藏", role: .destructive) {
                    store.clearWrongBook()
                }
                .disabled(store.wrongBookEntries().isEmpty)
            }
            Section {
                Text("真题听力与试卷首次使用时从 Gitee 按需下载，下载后可离线使用；答题记录仅保存在本机。")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("真题与听力")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            paperBytes = ExamPaperLoader.cachedBytes()
        }
    }

    private struct AudioBatch: Identifiable {
        let id: String
        let index: Int
        let exams: [ExamIndexEntry]
        let bytes: Int64
    }

    private func batches(for level: String) -> [AudioBatch] {
        let withAudio = ExamStore.shared.exams(level: level).filter { ExamStore.shared.audio(for: $0) != nil }
        var result: [AudioBatch] = []
        var idx = 0
        var start = 0
        while start < withAudio.count {
            let slice = Array(withAudio[start..<min(start + 5, withAudio.count)])
            let bytes = slice.reduce(Int64(0)) { sum, exam in
                sum + Int64(ExamStore.shared.audio(for: exam)?.bytes ?? 0)
            }
            result.append(AudioBatch(id: "\(level)-\(idx)", index: idx + 1, exams: slice, bytes: bytes))
            idx += 1
            start += 5
        }
        return result
    }

    private func batchTitle(_ batch: AudioBatch) -> String {
        guard let first = batch.exams.first, let last = batch.exams.last else { return "" }
        if first.id == last.id { return first.title }
        return "\(first.title) – \(last.title)"
    }

    private func batchAction(_ batch: AudioBatch) -> some View {
        let items: [(examID: String, url: URL, bytes: Int64)] = batch.exams.compactMap { exam in
            guard let id = exam.examID, let entry = ExamStore.shared.audio(for: exam), let url = URL(string: entry.url) else { return nil }
            return (id, url, Int64(entry.bytes ?? 0))
        }
        let downloaded = batch.exams.filter { ($0.examID.map { audioCache.hasLocal($0) } ?? false) }.count
        let isActive = audioCache.batchActive && audioCache.batchID == batch.id
        let isCompleted = downloaded == batch.exams.count && !batch.exams.isEmpty
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(batchTitle(batch))
                    .font(.system(size: 17))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text("\(batch.exams.count) 套 · \(byteText(batch.bytes)) · 已下载 \(downloaded)/\(batch.exams.count)")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            if isActive {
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
            } else if isCompleted {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.doneGreen)
            } else {
                Button("下载") {
                    audioCache.startBatch(id: batch.id, items)
                }
                .font(.system(size: 15, weight: .medium))
                .buttonStyle(.bordered)
                .tint(.brandAccent)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var audioPreloadSection: some View {
        Section {
            Picker("级别", selection: $selectedLevel) {
                ForEach(levels, id: \.self) { level in
                    Text(level).tag(level)
                }
            }
            .pickerStyle(.segmented)

            ForEach(batches(for: selectedLevel)) { batch in
                batchAction(batch)
            }
        } header: {
            Text("听力预下载")
        }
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
