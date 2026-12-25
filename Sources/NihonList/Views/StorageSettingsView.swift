import SwiftUI

/// 存储空间：一页管理所有离线资源与缓存（预下载 / 占用 / 删除）。
/// 单词发音按词库区分：标准词为 NHK 真人发音，扩展词为 TTS 合成音频。
struct StorageSettingsView: View {
    @ObservedObject private var audioCache = AudioCache.shared
    @ObservedObject private var exampleAudioCache = ExampleAudioCache.shared
    @ObservedObject private var paperCache = ExamPaperCache.shared
    @ObservedObject private var pictureStore = ExamPictureStore.shared
    // 整套听力 / 逐题片段缓存只在本页对应行（叶子视图）里订阅：
    // 下载进度每 1% 发布一次，父视图不再观察，避免整页重绘。
    private var examAudioCache: ExamAudioCache { ExamAudioCache.shared }
    private var clipCache: ExamClipCache { ExamClipCache.shared }

    /// 真题预下载的级别，独立于真题首页的级别筛选。
    @AppStorage("examPreloadSelectedLevel") private var selectedLevel: String = "N1"

    /// 发音缓存数量与字节数不是 @Published，用刷新计数触发重算。
    @State private var audioStatVersion = 0
    @State private var confirmDownloadLibrary: VocabLibrary?
    @State private var confirmDownloadExamples = false
    @State private var confirmDownloadGrammar = false
    @State private var pendingClear: StorageClear?

    private enum StorageClear: Identifiable {
        case audio(VocabLibrary)
        case exampleAudio
        case grammarAudio
        case paper
        case paperLevel(level: String, examIDs: [String])
        case examAudio
        case examAudioLevel(level: String, examIDs: [String])
        case clip
        case clipLevel(level: String, examIDs: [String])
        case pictures

        var id: String {
            switch self {
            case .audio(let library): return "audio-\(library.rawValue)"
            case .exampleAudio: return "exampleAudio"
            case .grammarAudio: return "grammarAudio"
            case .paper: return "paper"
            case .paperLevel(let level, _): return "paper-\(level)"
            case .examAudio: return "examAudio"
            case .examAudioLevel(let level, _): return "examAudio-\(level)"
            case .clip: return "clip"
            case .clipLevel(let level, _): return "clip-\(level)"
            case .pictures: return "pictures"
            }
        }

        var title: String {
            switch self {
            case .audio(let library): return "删除\(library == .standard ? "标准词" : "扩展词")发音缓存？"
            case .exampleAudio: return "删除例句发音缓存？"
            case .grammarAudio: return "删除语法发音缓存？"
            case .paper: return "删除试卷缓存？"
            case .paperLevel(let level, _): return "删除 \(level) 试卷缓存？"
            case .examAudio: return "删除整套听力缓存？"
            case .examAudioLevel(let level, _): return "删除 \(level) 整套听力缓存？"
            case .clip: return "删除逐题听力片段缓存？"
            case .clipLevel(let level, _): return "删除 \(level) 逐题听力片段？"
            case .pictures: return "删除真题配图缓存？"
            }
        }

        var message: String {
            switch self {
            case .paperLevel(let level, let examIDs):
                return "将删除已下载的 \(examIDs.count) 套 \(level) 真题试卷，不影响其他级别与学习记录；再次用到时可重新下载。"
            case .examAudioLevel(let level, let examIDs):
                return "将删除已下载的 \(examIDs.count) 套 \(level) 整套听力，不影响其他级别与学习记录；再次用到时可重新下载。"
            case .clipLevel(let level, let examIDs):
                return "将删除已下载的 \(examIDs.count) 套 \(level) 逐题听力片段，不影响其他级别与学习记录；再次用到时可重新下载。"
            default:
                return "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。"
            }
        }
    }

    private let levels = ["N5", "N4", "N3", "N2", "N1"]
    private var allExams: [ExamIndexEntry] { ExamStore.shared.allExams }

    private var paperBatchID: String { "paper-\(selectedLevel)" }
    private var audioBatchID: String { "audio-\(selectedLevel)" }
    private var clipBatchID: String { "clip-\(selectedLevel)" }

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

    private var clipItems: [(examID: String, url: URL, bytes: Int64)] {
        selectedExams.compactMap { exam in
            guard let id = exam.examID,
                  let entry = ExamClipStore.shared.clip(for: exam),
                  let url = URL(string: entry.url) else { return nil }
            return (entry.examID ?? id, url, Int64(entry.bytes))
        }
    }

    var body: some View {
        Form {
            topSection
            preloadSection
            cachedSection
        }
        .navigationTitle("存储空间")
        .navigationBarTitleDisplayMode(.inline)
        .readableFormWidth()
        .onAppear {
            paperCache.refresh()
            exampleAudioCache.refreshStats()
            pictureStore.refreshStats()
            bumpAudioStat()
        }
        .confirmationDialog(
            downloadDialogTitle,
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
            Text("共 \(VocabStore.shared.wordIDs(for: library).count) 个\(library.title)发音，建议使用 Wi-Fi。")
        }
        .confirmationDialog(
            "下载例句发音？",
            isPresented: $confirmDownloadExamples,
            titleVisibility: .visible
        ) {
            Button("下载") {
                exampleAudioCache.downloadAllExamples()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(exampleAudioCache.exampleTotalCount) 个例句发音，\(approxSizeText(exampleAudioPackageBytes))，建议使用 Wi-Fi。")
        }
        .confirmationDialog(
            "下载语法发音？",
            isPresented: $confirmDownloadGrammar,
            titleVisibility: .visible
        ) {
            Button("下载") {
                exampleAudioCache.downloadAllGrammar()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(exampleAudioCache.grammarTotalCount) 个语法发音，\(approxSizeText(grammarAudioPackageBytes))，建议使用 Wi-Fi。")
        }
        .confirmationDialog(
            pendingClear?.title ?? "",
            isPresented: Binding(
                get: { pendingClear != nil },
                set: { if !$0 { pendingClear = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingClear
        ) { item in
            Button("删除", role: .destructive) {
                performClear(item)
                pendingClear = nil
            }
            Button("取消", role: .cancel) { pendingClear = nil }
        } message: { item in
            Text(item.message)
        }
    }

    @ViewBuilder
    private var topSection: some View {
        Section {
            StorageTotalCachedRow()
        } footer: {
            Text("未预下载也可正常学习，使用时会自动按需下载并缓存。")
        }
    }

    @ViewBuilder
    private var preloadSection: some View {
        Section {
            wordAudioRow(for: .standard)
            wordAudioRow(for: .extended)
        } header: {
            Text("词库发音")
        }

        Section {
            exampleAudioRow
        } header: {
            Text("例句发音")
        }

        Section {
            grammarAudioRow
        } header: {
            Text("语法发音")
        }

        Section {
            Picker("级别", selection: $selectedLevel) {
                ForEach(levels, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)

            paperRow
            ExamAudioPreloadRow(level: selectedLevel, items: audioItems, batchID: audioBatchID) { ids in
                pendingClear = .examAudioLevel(level: selectedLevel, examIDs: ids)
            }
            ExamClipPreloadRow(level: selectedLevel, items: clipItems, batchID: clipBatchID) { ids in
                pendingClear = .clipLevel(level: selectedLevel, examIDs: ids)
            }
        } header: {
            Text("真题资源")
        }
    }

    @ViewBuilder
    private var cachedSection: some View {
        Section("已缓存") {
            ForEach(VocabLibrary.allCases, id: \.self) { library in
                cachedAudioRow(for: library)
            }
            cachedRow(icon: "quote.bubble", title: "例句发音", value: byteText(exampleAudioCache.exampleCachedBytes), clear: .exampleAudio, disabled: exampleAudioCache.exampleCachedCount == 0 || exampleAudioCache.isDownloadingExamples)
            cachedRow(icon: "text.book.closed", title: "语法发音", value: byteText(exampleAudioCache.grammarCachedBytes), clear: .grammarAudio, disabled: exampleAudioCache.grammarCachedCount == 0 || exampleAudioCache.isDownloadingGrammar)
            cachedRow(icon: "doc.text", title: "试卷", value: byteText(paperCache.cachedBytes), clear: .paper, disabled: paperCache.cachedBytes == 0)
            ExamAudioCachedRow { pendingClear = .examAudio }
            ExamClipCachedRow { pendingClear = .clip }
            cachedRow(icon: "photo", title: "真题配图", value: byteText(pictureStore.cachedBytes), clear: .pictures, disabled: pictureStore.cachedBytes == 0)
        }
    }

    private func cachedAudioRow(for library: VocabLibrary) -> some View {
        _ = audioStatVersion
        return cachedRow(
            icon: "speaker.wave.2",
            title: library == .standard ? "标准词发音" : "扩展词发音",
            value: byteText(audioCache.cachedBytes(for: library)),
            clear: .audio(library),
            disabled: audioCache.cachedCount(for: library) == 0 || isDownloading(library)
        )
    }

    private func cachedRow(icon: String, title: String, value: String, clear: StorageClear, disabled: Bool) -> some View {
        StorageRow(icon: icon, title: title, value: value) {
            actionButton("删除") { pendingClear = clear }
                .disabled(disabled)
        }
    }

    private var downloadDialogTitle: String {
        guard let library = confirmDownloadLibrary else { return "" }
        return "下载\(library == .standard ? "标准词" : "扩展词")发音？"
    }

    private func performClear(_ item: StorageClear) {
        switch item {
        case .audio(let library):
            audioCache.clearCache(for: library)
            bumpAudioStat()
        case .exampleAudio:
            exampleAudioCache.clearExampleCache()
        case .grammarAudio:
            exampleAudioCache.clearGrammarCache()
        case .paper:
            paperCache.clearAll()
        case .paperLevel(_, let examIDs):
            paperCache.remove(examIDs: examIDs)
        case .examAudio:
            examAudioCache.clearAll()
        case .examAudioLevel(_, let examIDs):
            examAudioCache.remove(examIDs: examIDs)
        case .clip:
            clipCache.clearAll()
        case .clipLevel(_, let examIDs):
            clipCache.remove(examIDs: examIDs)
        case .pictures:
            pictureStore.clearCache()
        }
    }

    // MARK: - 预下载行

    private func isDownloading(_ library: VocabLibrary) -> Bool {
        audioCache.isDownloadingAll && audioCache.downloadAllLibrary == library
    }

    private func wordAudioRow(for library: VocabLibrary) -> some View {
        _ = audioStatVersion
        let total = VocabStore.shared.wordIDs(for: library).count
        let cached = audioCache.cachedCount(for: library)
        let active = isDownloading(library)
        let packageSize = approxSizeText(wordAudioPackageBytes(for: library))
        return StorageRow(
            icon: "speaker.wave.2.fill",
            title: library == .standard ? "标准词发音" : "扩展词发音",
            detail: active
                ? "正在下载 \(min(audioCache.downloadAllCompleted + 1, audioCache.downloadAllTotal)) / \(audioCache.downloadAllTotal) 个"
                : "\(library == .standard ? "NHK 真人" : "TTS 合成") · 已下载 \(cached) / \(total) 个",
            value: active ? nil : packageSize,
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

    private var exampleAudioRow: some View {
        let total = exampleAudioCache.exampleTotalCount
        let cached = exampleAudioCache.exampleCachedCount
        let active = exampleAudioCache.isDownloadingExamples
        return StorageRow(
            icon: "quote.bubble",
            title: "例句发音",
            detail: active
                ? "正在下载 \(min(exampleAudioCache.downloadCompleted + 1, exampleAudioCache.downloadTotal)) / \(exampleAudioCache.downloadTotal) 个"
                : "单词例句 · 已下载 \(cached) / \(total) 个",
            value: active ? nil : approxSizeText(exampleAudioPackageBytes),
            trailing: {
                if active {
                    HStack(spacing: 12) {
                        ProgressView(
                            value: Double(exampleAudioCache.downloadCompleted),
                            total: Double(max(exampleAudioCache.downloadTotal, 1))
                        )
                        .frame(width: 56)
                        .tint(.brandAccent)
                        actionButton(exampleAudioCache.isCancellingDownload ? "取消中" : "取消") {
                            exampleAudioCache.cancelDownload()
                        }
                        .disabled(exampleAudioCache.isCancellingDownload)
                    }
                } else {
                    actionButton(total > 0 && cached >= total ? "已下载" : "下载") {
                        confirmDownloadExamples = true
                    }
                    .disabled(total == 0 || cached >= total || exampleAudioCache.downloadKind != nil)
                }
            }
        )
    }

    private var grammarAudioRow: some View {
        let total = exampleAudioCache.grammarTotalCount
        let cached = exampleAudioCache.grammarCachedCount
        let active = exampleAudioCache.isDownloadingGrammar
        return StorageRow(
            icon: "speaker.wave.2.fill",
            title: "语法发音",
            detail: active
                ? "正在下载 \(min(exampleAudioCache.downloadCompleted + 1, exampleAudioCache.downloadTotal)) / \(exampleAudioCache.downloadTotal) 个"
                : "句型与例句 · 已下载 \(cached) / \(total) 个",
            value: active ? nil : approxSizeText(grammarAudioPackageBytes),
            trailing: {
                if active {
                    HStack(spacing: 12) {
                        ProgressView(
                            value: Double(exampleAudioCache.downloadCompleted),
                            total: Double(max(exampleAudioCache.downloadTotal, 1))
                        )
                        .frame(width: 56)
                        .tint(.brandAccent)
                        actionButton(exampleAudioCache.isCancellingDownload ? "取消中" : "取消") {
                            exampleAudioCache.cancelDownload()
                        }
                        .disabled(exampleAudioCache.isCancellingDownload)
                    }
                } else {
                    actionButton(total > 0 && cached >= total ? "已下载" : "下载") {
                        confirmDownloadGrammar = true
                    }
                    .disabled(total == 0 || cached >= total || exampleAudioCache.downloadKind != nil)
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
                : "\(selectedLevel) · 已缓存 \(cached) / \(exams.count) 套",
            value: active ? nil : approxSizeText(selectedPaperPackageBytes),
            trailing: {
                if active {
                    HStack(spacing: 12) {
                        ProgressView(value: fraction)
                            .frame(width: 56)
                            .tint(.brandAccent)
                        actionButton("取消") { paperCache.cancelBatch() }
                    }
                } else if !exams.isEmpty && cached == exams.count {
                    actionButton("删除", isDestructive: true) {
                        let ids = exams.compactMap { $0.examID }.filter { !$0.isEmpty }
                        pendingClear = .paperLevel(level: selectedLevel, examIDs: ids)
                    }
                } else {
                    actionButton("下载") {
                        paperCache.startBatch(id: paperBatchID, exams: exams)
                    }
                    .disabled(exams.isEmpty)
                }
            }
        )
    }

    // MARK: - 资源包大小估算

    /// 词库发音整包大小：按 R2 上实际文件抽样均值估算（NHK 约 10 KB/词，TTS 约 19 KB/词）。
    private func wordAudioPackageBytes(for library: VocabLibrary) -> Int64 {
        let count = Int64(VocabStore.shared.wordIDs(for: library).count)
        let perFile: Int64 = library == .standard ? 10_000 : 18_800
        return count * perFile
    }

    /// 例句发音整包大小：按 R2 上实际文件抽样均值估算（约 34 KB/个）。
    private var exampleAudioPackageBytes: Int64 {
        Int64(exampleAudioCache.exampleTotalCount) * 34_000
    }

    /// 语法发音整包大小：按 R2 上实际文件抽样均值估算（约 37 KB/个）。
    private var grammarAudioPackageBytes: Int64 {
        Int64(exampleAudioCache.grammarTotalCount) * 37_000
    }

    /// 试卷整包大小：按单套 json.gz 约 280 KB 估算。
    private var selectedPaperPackageBytes: Int64 {
        Int64(selectedExams.count) * 280_000
    }

    /// 整套听力整包大小：直接累加索引里每套音频的实际字节数。
    private var selectedAudioPackageBytes: Int64 {
        let total = audioItems.reduce(Int64(0)) { $0 + $1.bytes }
        return total > 0 ? total : Int64(audioItems.count) * 20_000_000
    }

    /// 逐题听力片段整包大小：直接累加索引里每套片段包的实际字节数。
    private var selectedClipPackageBytes: Int64 {
        let total = clipItems.reduce(Int64(0)) { $0 + $1.bytes }
        return total > 0 ? total : Int64(clipItems.count) * 18_000_000
    }

    /// 近似体积文案：大文件取整，避免“约 908.5 MB”这种过度精确。
    private func approxSizeText(_ bytes: Int64) -> String {
        storageApproxSizeText(bytes)
    }

    // MARK: - 辅助

    private func actionButton(_ title: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(isDestructive ? .red : .brandAccent)
            .buttonStyle(.plain)
    }

    private func bumpAudioStat() {
        audioStatVersion += 1
    }

    /// 设置首页摘要用：本机已下载资源总占用。
    static var totalCachedText: String {
        let total = AudioCache.shared.cachedBytes + ExampleAudioCache.shared.cachedBytes
            + ExamPaperCache.shared.cachedBytes + ExamAudioCache.shared.cachedBytes
            + ExamClipCache.shared.cachedBytes + ExamPictureStore.shared.cachedBytes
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
        storageByteText(bytes)
    }
}

// MARK: - 叶子视图（各自订阅对应缓存，避免整页跟随进度重绘）

/// 顶部「已下载资源」合计：单独作为叶子订阅各缓存，其余页面不跟随进度刷新。
private struct StorageTotalCachedRow: View {
    @ObservedObject private var audioCache = AudioCache.shared
    @ObservedObject private var exampleAudioCache = ExampleAudioCache.shared
    @ObservedObject private var paperCache = ExamPaperCache.shared
    @ObservedObject private var examAudioCache = ExamAudioCache.shared
    @ObservedObject private var clipCache = ExamClipCache.shared
    @ObservedObject private var pictureStore = ExamPictureStore.shared

    var body: some View {
        let total = audioCache.cachedBytes + exampleAudioCache.cachedBytes + paperCache.cachedBytes
            + examAudioCache.cachedBytes + clipCache.cachedBytes + pictureStore.cachedBytes
        StorageRow(icon: "arrow.down.circle", title: "已下载资源", value: storageByteText(total))
    }
}

private struct ExamAudioCachedRow: View {
    @ObservedObject var cache = ExamAudioCache.shared
    let onClear: () -> Void

    var body: some View {
        StorageRow(icon: "headphones", title: "整套听力", value: storageByteText(cache.cachedBytes)) {
            StorageActionButton(title: "删除", action: onClear)
                .disabled(cache.cachedBytes == 0)
        }
    }
}

private struct ExamClipCachedRow: View {
    @ObservedObject var cache = ExamClipCache.shared
    let onClear: () -> Void

    var body: some View {
        StorageRow(icon: "waveform.path.ecg", title: "逐题听力片段", value: storageByteText(cache.cachedBytes)) {
            StorageActionButton(title: "删除", action: onClear)
                .disabled(cache.cachedBytes == 0)
        }
    }
}

/// 整套听力预下载行：观察整套听力缓存（含进度），只重绘这一行。
private struct ExamAudioPreloadRow: View {
    let level: String
    let items: [(examID: String, url: URL, bytes: Int64)]
    let batchID: String
    let onDelete: ([String]) -> Void
    @ObservedObject private var cache = ExamAudioCache.shared

    var body: some View {
        let downloaded = items.filter { cache.hasLocal($0.examID) }.count
        let active = cache.batchActive && cache.batchID == batchID
        let current = cache.batchCurrentID.flatMap { cache.progress[$0] } ?? 0
        let fraction = cache.batchTotal > 0
            ? min(1, (Double(cache.batchDone) + current) / Double(cache.batchTotal))
            : 0
        let totalBytes = items.reduce(Int64(0)) { $0 + $1.bytes }
        let packageBytes = totalBytes > 0 ? totalBytes : Int64(items.count) * 20_000_000
        StorageRow(
            icon: "headphones.circle",
            title: "整套听力",
            detail: active
                ? "正在下载 \(min(cache.batchDone + 1, cache.batchTotal)) / \(cache.batchTotal) 套"
                : "\(level) · 已缓存 \(downloaded) / \(items.count) 套",
            value: active ? nil : storageApproxSizeText(packageBytes),
            trailing: {
                if active {
                    HStack(spacing: 12) {
                        ProgressView(value: fraction)
                            .frame(width: 56)
                            .tint(.brandAccent)
                        StorageActionButton(title: "取消") { cache.cancelBatch() }
                    }
                } else if !items.isEmpty && downloaded == items.count {
                    StorageActionButton(title: "删除", isDestructive: true) {
                        onDelete(items.map { $0.examID })
                    }
                } else {
                    StorageActionButton(title: "下载") {
                        cache.startBatch(id: batchID, items)
                    }
                    .disabled(items.isEmpty)
                }
            }
        )
    }
}

/// 逐题听力片段预下载行：同上，只订阅片段缓存。
private struct ExamClipPreloadRow: View {
    let level: String
    let items: [(examID: String, url: URL, bytes: Int64)]
    let batchID: String
    let onDelete: ([String]) -> Void
    @ObservedObject private var cache = ExamClipCache.shared

    var body: some View {
        let downloaded = items.filter { cache.hasLocal($0.examID) }.count
        let active = cache.batchActive && cache.batchID == batchID
        let current = cache.batchCurrentID.flatMap { cache.progress[$0] } ?? 0
        let fraction = cache.batchTotal > 0
            ? min(1, (Double(cache.batchDone) + current) / Double(cache.batchTotal))
            : 0
        let totalBytes = items.reduce(Int64(0)) { $0 + $1.bytes }
        let packageBytes = totalBytes > 0 ? totalBytes : Int64(items.count) * 18_000_000
        StorageRow(
            icon: "waveform.path.ecg",
            title: "逐题听力片段",
            detail: active
                ? "正在下载 \(min(cache.batchDone + 1, cache.batchTotal)) / \(cache.batchTotal) 套"
                : "\(level) · 已缓存 \(downloaded) / \(items.count) 套",
            value: active ? nil : storageApproxSizeText(packageBytes),
            trailing: {
                if active {
                    HStack(spacing: 12) {
                        ProgressView(value: fraction)
                            .frame(width: 56)
                            .tint(.brandAccent)
                        StorageActionButton(title: "取消") { cache.cancelBatch() }
                    }
                } else if !items.isEmpty && downloaded == items.count {
                    StorageActionButton(title: "删除", isDestructive: true) {
                        onDelete(items.map { $0.examID })
                    }
                } else {
                    StorageActionButton(title: "下载") {
                        cache.startBatch(id: batchID, items)
                    }
                    .disabled(items.isEmpty)
                }
            }
        )
    }
}

private struct StorageActionButton: View {
    let title: String
    var isDestructive: Bool = false
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(isDestructive ? .red : .brandAccent)
            .buttonStyle(.plain)
    }
}

private func storageApproxSizeText(_ bytes: Int64) -> String {
    guard bytes > 0 else { return "大小未知" }
    let mb = Double(bytes) / 1_048_576
    if mb >= 1024 {
        return String(format: "约 %.1f GB", mb / 1024)
    }
    if mb >= 1 {
        return String(format: "约 %.0f MB", mb)
    }
    return String(format: "约 %.0f KB", Double(bytes) / 1024)
}

private func storageByteText(_ bytes: Int64) -> String {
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

/// 存储空间行：图标 + 标题（可选说明）+ 右侧占用大小 / 操作。
private struct StorageRow<Trailing: View>: View {
    let icon: String
    let title: String
    var detail: String? = nil
    var value: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    init(
        icon: String,
        title: String,
        detail: String? = nil,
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
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular))
                .foregroundColor(.brandAccent)
                .frame(width: 22, alignment: .center)

            VStack(alignment: .leading, spacing: 3) {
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
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .padding(.vertical, 3)
    }
}
