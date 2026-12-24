import SwiftUI

/// 存储空间：一页管理所有离线资源与缓存。
/// 每行一项：线性图标 + 标题 + 具体说明 + 右对齐占用大小 + 预下载 / 删除。
/// 单词发音按词库区分：标准词为 NHK 真人发音，扩展词为 TTS 合成音频。
struct StorageSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var audioCache = AudioCache.shared
    @ObservedObject private var exampleAudioCache = ExampleAudioCache.shared
    @ObservedObject private var paperCache = ExamPaperCache.shared
    @ObservedObject private var examAudioCache = ExamAudioCache.shared
    @ObservedObject private var clipCache = ExamClipCache.shared
    @ObservedObject private var progress = ExamProgressStore.shared

    /// 真题预下载的级别，独立于真题首页的级别筛选。
    @AppStorage("examPreloadSelectedLevel") private var selectedLevel: String = "N1"

    /// 发音缓存数量与字节数不是 @Published，用刷新计数触发重算。
    @State private var audioStatVersion = 0
    @State private var confirmDownloadLibrary: VocabLibrary?
    @State private var pendingDataClear: DataClear?

    private enum DataClear: Identifiable {
        case answers
        case wrongBook

        var id: Self { self }
        var title: String {
            switch self {
            case .answers: return "清除答题记录？"
            case .wrongBook: return "清空错题本与收藏本？"
            }
        }
        var message: String {
            switch self {
            case .answers: return "练习与模考的作答统计会被清空，且无法恢复。"
            case .wrongBook: return "手动加入的错题与收藏的题目会被清空，且无法恢复。"
            }
        }
        var label: String { "清除" }
    }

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

    private var totalDownloadedBytes: Int64 {
        audioCache.cachedBytes + exampleAudioCache.cachedBytes + paperCache.cachedBytes
            + examAudioCache.cachedBytes + clipCache.cachedBytes
    }

    private var audioDownloadedCount: Int {
        allExams.filter { exam in
            guard let id = exam.examID, ExamStore.shared.audio(for: exam) != nil else { return false }
            return examAudioCache.hasLocal(id)
        }.count
    }

    private var clipCachedCount: Int {
        allExams.filter { exam in
            guard let id = exam.examID else { return false }
            return clipCache.hasLocal(id)
        }.count
    }

    var body: some View {
        Form {
            Section {
                StorageRow(
                    icon: "arrow.down.circle",
                    title: "已下载",
                    detail: "单词发音、试卷与听力占用的本机空间",
                    value: byteText(totalDownloadedBytes)
                )
            }

            Section("预下载") {
                Picker("级别", selection: $selectedLevel) {
                    ForEach(levels, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)

                wordAudioRow(for: .standard)
                wordAudioRow(for: .extended)
                paperRow
                audioRow
            }

            Section("存储占用") {
                ForEach(VocabLibrary.allCases, id: \.self) { library in
                    StorageRow(
                        icon: "speaker.wave.2",
                        title: library == .standard ? "标准词发音" : "扩展词发音",
                        detail: library == .standard
                            ? "NHK 真人发音，点读时按需缓存，删除后联网可重新获取。"
                            : "TTS 合成发音，点读时按需缓存，删除后联网可重新获取。",
                        value: byteText(audioCache.cachedBytes(for: library))
                    ) {
                        actionButton("删除") {
                            audioCache.clearCache(for: library)
                            bumpAudioStat()
                        }
                        .disabled(audioCache.cachedCount(for: library) == 0 || isDownloading(library))
                    }
                }

                StorageRow(
                    icon: "quote.bubble",
                    title: "例句发音",
                    detail: "点读例句与语法句型时缓存的真人 / TTS 合成音频，删除后联网可重新获取。",
                    value: byteText(exampleAudioCache.cachedBytes)
                ) {
                    actionButton("删除") { exampleAudioCache.clearCache() }
                    .disabled(exampleAudioCache.cachedCount == 0)
                }

                StorageRow(
                    icon: "doc.text",
                    title: "试卷缓存",
                    detail: "已下载的真题试卷正文，删除后打开试卷时联网重新获取。",
                    value: byteText(paperCache.cachedBytes)
                ) {
                    actionButton("删除") { paperCache.clearAll() }
                    .disabled(paperCache.cachedBytes == 0)
                }

                StorageRow(
                    icon: "headphones",
                    title: "听力音频",
                    detail: "按级别下载的整套听力，删除后播放时联网重新获取。",
                    value: byteText(examAudioCache.cachedBytes)
                ) {
                    actionButton("删除") { examAudioCache.clearAll() }
                    .disabled(examAudioCache.cachedBytes == 0)
                }

                StorageRow(
                    icon: "waveform.path.ecg",
                    title: "逐题听力片段",
                    detail: "逐题讲解时按需缓存的音频片段，删除后重新播放时获取。",
                    value: byteText(clipCache.cachedBytes)
                ) {
                    actionButton("删除") { clipCache.clearAll() }
                    .disabled(clipCache.cachedBytes == 0)
                }
            }

            Section("学习数据") {
                StorageRow(
                    icon: "checkmark.circle",
                    title: "答题记录",
                    detail: "练习与模考的作答统计，清除后不可恢复。",
                    value: "\(progress.totalAnswered) 题"
                ) {
                    actionButton("清除") { pendingDataClear = .answers }
                    .disabled(progress.totalAnswered == 0)
                }

                StorageRow(
                    icon: "bookmark",
                    title: "错题本与收藏本",
                    detail: "手动加入的错题与收藏的题目，清除后不可恢复。",
                    value: "\(store.wrongBookEntries().count) 道"
                ) {
                    actionButton("清除") { pendingDataClear = .wrongBook }
                    .disabled(store.wrongBookEntries().isEmpty)
                }
            }
        }
        .navigationTitle("存储空间")
        .navigationBarTitleDisplayMode(.inline)
        .readableFormWidth()
        .onAppear {
            paperCache.refresh()
            exampleAudioCache.refreshStats()
            bumpAudioStat()
        }
        .confirmationDialog(
            confirmDownloadLibrary.map { "下载\($0 == .standard ? "标准词" : "扩展词")发音？" } ?? "",
            isPresented: Binding(
                get: { confirmDownloadLibrary != nil },
                set: { if !$0 { confirmDownloadLibrary = nil } }
            ),
            titleVisibility: .visible,
            presenting: confirmDownloadLibrary
        ) { library in
            Button("下载") {
                let ids = VocabStore.shared.wordIDs(for: library)
                audioCache.downloadAll(ids: ids, library: library)
            }
            Button("取消", role: .cancel) { confirmDownloadLibrary = nil }
        } message: { library in
            Text("将下载\(library == .standard ? "标准词库" : "扩展词库")的全部\(library == .standard ? "NHK 真人" : "TTS 合成")发音，共 \(VocabStore.shared.wordIDs(for: library).count) 个，建议使用 Wi-Fi。")
        }
        .confirmationDialog(
            pendingDataClear?.title ?? "",
            isPresented: Binding(
                get: { pendingDataClear != nil },
                set: { if !$0 { pendingDataClear = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDataClear
        ) { item in
            Button(item.label, role: .destructive) {
                switch item {
                case .answers: progress.resetAll()
                case .wrongBook: store.clearWrongBook()
                }
                pendingDataClear = nil
            }
            Button("取消", role: .cancel) { pendingDataClear = nil }
        } message: { item in
            Text(item.message)
        }
    }

    // MARK: - 资源行

    private func isDownloading(_ library: VocabLibrary) -> Bool {
        audioCache.isDownloadingAll && audioCache.downloadAllLibrary == library
    }

    private func wordAudioRow(for library: VocabLibrary) -> some View {
        _ = audioStatVersion
        let total = VocabStore.shared.wordIDs(for: library).count
        let cached = audioCache.cachedCount(for: library)
        let active = isDownloading(library)
        return StorageRow(
            icon: "speaker.wave.2.fill",
            title: library == .standard ? "标准词发音" : "扩展词发音",
            detail: active
                ? "正在下载 \(min(audioCache.downloadAllCompleted + 1, audioCache.downloadAllTotal)) / \(audioCache.downloadAllTotal) 个"
                : "\(audioCache.audioLabel(for: library)) · 已下载 \(cached) / \(total) 个",
            value: nil,
            trailing: {
                if active {
                    HStack(spacing: 12) {
                        ProgressView(
                            value: Double(audioCache.downloadAllCompleted),
                            total: Double(max(audioCache.downloadAllTotal, 1))
                        )
                        .frame(width: 56)
                        .tint(.brandAccent)
                        actionButton(audioCache.isCancellingDownload ? "取消中" : "取消") {
                            audioCache.cancelDownloadAll()
                        }
                        .disabled(audioCache.isCancellingDownload)
                    }
                } else {
                    actionButton(total > 0 && cached >= total ? "已下载" : "下载") {
                        confirmDownloadLibrary = library
                    }
                    .disabled(audioCache.isDownloadingAll || (total > 0 && cached >= total))
                }
            }
        )
    }

    private var paperRow: some View {
        let exams = selectedExams
        let cached = exams.filter { paperCache.hasLocal(examID: $0.examID ?? "") }.count
        let active = paperCache.batchActive && paperCache.batchID == paperBatchID
        let fraction = paperCache.batchTotal > 0
            ? min(1, Double(paperCache.batchDone) / Double(paperCache.batchTotal))
            : 0
        return StorageRow(
            icon: "doc.text",
            title: "真题试卷",
            detail: active
                ? "正在下载 \(min(paperCache.batchDone + 1, paperCache.batchTotal)) / \(paperCache.batchTotal) 套"
                : "\(selectedLevel) · 共 \(exams.count) 套 · 已缓存 \(cached) 套",
            value: nil,
            trailing: {
                if active {
                    HStack(spacing: 12) {
                        ProgressView(value: fraction)
                            .frame(width: 56)
                            .tint(.brandAccent)
                        actionButton("取消") { paperCache.cancelBatch() }
                    }
                } else {
                    actionButton(!exams.isEmpty && cached == exams.count ? "已下载" : "下载") {
                        paperCache.startBatch(id: paperBatchID, exams: exams)
                    }
                    .disabled(exams.isEmpty || cached == exams.count)
                }
            }
        )
    }

    private var audioRow: some View {
        let items = audioItems
        let downloaded = items.filter { examAudioCache.hasLocal($0.examID) }.count
        let active = examAudioCache.batchActive && examAudioCache.batchID == audioBatchID
        let current = examAudioCache.batchCurrentID.flatMap { examAudioCache.progress[$0] } ?? 0
        let fraction = examAudioCache.batchTotal > 0
            ? min(1, (Double(examAudioCache.batchDone) + current) / Double(examAudioCache.batchTotal))
            : 0
        return StorageRow(
            icon: "headphones.circle",
            title: "整套听力",
            detail: active
                ? "正在下载 \(min(examAudioCache.batchDone + 1, examAudioCache.batchTotal)) / \(examAudioCache.batchTotal) 套"
                : "\(selectedLevel) · 共 \(items.count) 套 · 已下载 \(downloaded) 套",
            value: nil,
            trailing: {
                if active {
                    HStack(spacing: 12) {
                        ProgressView(value: fraction)
                            .frame(width: 56)
                            .tint(.brandAccent)
                        actionButton("取消") { examAudioCache.cancelBatch() }
                    }
                } else {
                    actionButton(!items.isEmpty && downloaded == items.count ? "已下载" : "下载") {
                        examAudioCache.startBatch(id: audioBatchID, items)
                    }
                    .disabled(items.isEmpty || downloaded == items.count)
                }
            }
        )
    }

    // MARK: - 辅助

    private func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(.brandAccent)
            .buttonStyle(.plain)
    }

    private func bumpAudioStat() {
        audioStatVersion += 1
    }

    /// 设置首页摘要用：本机已下载资源总占用。
    static var totalCachedText: String {
        let total = AudioCache.shared.cachedBytes + ExampleAudioCache.shared.cachedBytes
            + ExamPaperCache.shared.cachedBytes + ExamAudioCache.shared.cachedBytes
            + ExamClipCache.shared.cachedBytes
        if total <= 0 { return "暂无离线资源" }
        let mb = Double(total) / 1_048_576
        if mb >= 1024 {
            return String(format: "已占用 %.1f GB", mb / 1024)
        }
        if mb < 1 {
            return String(format: "已占用 %.0f KB", Double(total) / 1024)
        }
        return String(format: "已占用 %.1f MB", mb)
    }

    private func byteText(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        let mb = Double(bytes) / 1_048_576
        if mb >= 1024 {
            return String(format: "%.1f GB", mb / 1024)
        }
        if mb < 1 {
            return String(format: "%.0f KB", Double(bytes) / 1024)
        }
        return String(format: "%.1f MB", mb)
    }
}

/// 存储空间行：图标列对齐、标题与说明在左、占用大小与操作在右。
private struct StorageRow<Trailing: View>: View {
    let icon: String
    let title: String
    let detail: String
    var value: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    init(
        icon: String,
        title: String,
        detail: String,
        value: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.icon = icon
        self.title = title
        self.detail = detail
        self.value = value
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular))
                .foregroundColor(.brandAccent)
                .frame(width: 24, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.primary)
                    Spacer(minLength: 8)
                    if let value, !value.isEmpty {
                        Text(value)
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    trailing()
                }
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }
}
