import SwiftUI

/// 错题本 / 收藏本：两本独立并列的本子，列表只呈现题干摘要，点进详情查看材料、选项、解析与 AI 解析。
/// 避免在 List 行内动态展开长内容导致的行高硬切与界面错乱。
struct WrongBookView: View {
    let kind: WrongBookKind
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var settledQuery = ""

    @State private var cachedEntries: [WrongBookCachedEntry] = []
    @State private var groups: [WrongBookGroup] = []
    @State private var totalCount = 0
    @State private var filteredCount = 0
    @State private var hasActiveQuery = false

    init(kind: WrongBookKind = .wrong) {
        self.kind = kind
    }

    var body: some View {
        NavigationStack {
            Group {
                if totalCount == 0 {
                    emptyContent
                } else {
                    VStack(spacing: 0) {
                        searchHeader

                        if groups.isEmpty {
                            noMatchContent
                        } else {
                            List {
                                ForEach(groups) { group in
                                    Section {
                                        WrongBookGroupHeader(group: group)
                                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                                            .listRowSeparator(.hidden)
                                        ForEach(group.entries) { entry in
                                            NavigationLink {
                                                WrongBookDetailView(entry: entry, kind: kind)
                                            } label: {
                                                WrongBookRow(entry: entry)
                                            }
                                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                                Button(role: .destructive) {
                                                    switch kind {
                                                    case .favorite:
                                                        store.toggleFavorite(entry)
                                                    case .wrong:
                                                        store.removeWrongBookKeepingFavorite(id: entry.id)
                                                    }
                                                } label: {
                                                    Label(kind == .favorite ? "取消收藏" : "移出错题本", systemImage: "trash")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .listStyle(.insetGrouped)
                            .listSectionSpacing(8)
                            .contentMargins(.top, 0, for: .scrollContent)
                        }
                    }
                }
            }
            .background(AppBackground())
            .onAppear {
                reloadEntries()
                applyFilter()
            }
            .onChange(of: store.state.wrongBook) { _, _ in reloadEntries() }
            .onChange(of: settledQuery) { _, _ in applyFilter() }
            .onDebouncedSearch(query) { value in settledQuery = value }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var summaryText: String {
        let unit = kind == .favorite ? "道收藏" : "道错题"
        if !hasActiveQuery {
            return "共 \(totalCount) \(unit) · \(groups.count) 套试卷"
        }
        return "找到 \(filteredCount) \(unit) · \(groups.count) 套试卷"
    }

    private var searchHeader: some View {
        VStack(spacing: 8) {
            SearchField(
                placeholder: kind == .favorite ? "搜索收藏本：题干、选项或解析" : "搜索错题本：题干、选项或解析",
                text: $query
            )
            HStack {
                Text(summaryText)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private var noMatchContent: some View {
        List {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 30))
                    .foregroundColor(.secondary)
                Text(kind == .favorite ? "没有匹配的收藏" : "没有匹配的错题")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                Text("题干、材料、选项、答案与解析都会参与匹配。")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .listRowSeparator(.hidden)
        }
        .listStyle(.insetGrouped)
    }

    private var emptyContent: some View {
        List {
            VStack(spacing: 12) {
                Image(systemName: kind == .favorite ? "star" : "bookmark")
                    .font(.system(size: 28))
                    .foregroundColor(.secondary)
                Text(kind == .favorite ? "还没有收藏的题目" : "还没有错题")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                Text(kind == .favorite
                     ? "在真题练习或考试里点「收藏题目」，做对但想回看的题也会单独保存。"
                     : "在真题练习或考试里点题目上的「加入错题本」即可收录，题干、选项与所属材料一并保存。")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .listRowSeparator(.hidden)
        }
        .listStyle(.insetGrouped)
    }

    /// 读取条目并预计算每条搜索文本，只在错题 / 收藏数据变化时执行。
    private func reloadEntries() {
        let entries = store.wrongBookEntries(kind: kind)
        totalCount = entries.count
        cachedEntries = entries.map { entry in
            var fields: [String] = [
                entry.stem ?? "",
                entry.material ?? "",
                entry.materialTranslation ?? "",
                entry.analysis ?? "",
                entry.examTitle ?? "",
                entry.sectionTitle ?? "",
                entry.categoryTitle ?? "",
                entry.source
            ]
            let options = entry.options ?? []
            fields.append(contentsOf: options)
            if let ci = entry.correctIndex, ci >= 0, ci < options.count {
                fields.append(options[ci])
            }
            return WrongBookCachedEntry(
                entry: entry,
                searchText: SearchTextNormalizer.normalize(fields.joined(separator: " "))
            )
        }
        applyFilter()
    }

    /// 在已缓存的搜索文本上过滤，再按试卷分组；不在 body 中重复归一化长文本。
    private func applyFilter() {
        let toks = SearchIndex.tokens(from: settledQuery)
        hasActiveQuery = !toks.isEmpty
        let filtered: [WrongBookEntry]
        if toks.isEmpty {
            filtered = cachedEntries.map { $0.entry }
        } else {
            filtered = cachedEntries.filter { item in
                toks.allSatisfy { item.searchText.contains($0) }
            }.map { $0.entry }
        }
        filteredCount = filtered.count
        groups = makeGroups(filtered)
    }

    /// 按试卷分组：组顺序跟随最近一次收录时间，组内按题号升序。
    private func makeGroups(_ entries: [WrongBookEntry]) -> [WrongBookGroup] {
        var order: [String] = []
        var buckets: [String: [WrongBookEntry]] = [:]
        for entry in entries {
            let key = entry.examID ?? entry.examKey ?? entry.examTitle ?? "unknown"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(entry)
        }
        return order.compactMap { key in
            guard let list = buckets[key], let first = list.first else { return nil }
            let sorted = list.sorted { a, b in
                let na = a.questionNumber ?? Int.max
                let nb = b.questionNumber ?? Int.max
                if na != nb { return na < nb }
                return a.addedAt > b.addedAt
            }
            let title = first.examTitle ?? ""
            return WrongBookGroup(
                id: key,
                tag: first.examTag,
                title: title.isEmpty ? "未知试卷" : title,
                entries: sorted
            )
        }
    }
}

private struct WrongBookCachedEntry: Identifiable {
    let entry: WrongBookEntry
    let searchText: String
    var id: String { entry.id }
}

// MARK: - 按试卷分组

private struct WrongBookGroup: Identifiable {
    let id: String
    let tag: String?
    let title: String
    let entries: [WrongBookEntry]
}

private struct WrongBookGroupHeader: View {
    let group: WrongBookGroup

    var body: some View {
        HStack(spacing: 6) {
            if let tag = group.tag, !tag.isEmpty {
                Text("JLPT \(tag)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.brandAccent)
            }
            Text(group.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text("\(group.entries.count) 题")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .textCase(nil)
    }
}

// MARK: - 列表行：题干摘要（最多两行，超出省略）

private struct WrongBookRow: View {
    let entry: WrongBookEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let category = entry.categoryTitle, !category.isEmpty {
                    Text(category)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                if let num = entry.questionNumber {
                    Text("第 \(num) 题")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                if entry.isFavorite ?? false {
                    Image(systemName: "star.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Color.brandAccent)
                }
                if !entry.source.isEmpty && entry.source != "收藏" {
                    Text(entry.source)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            if entry.hasStem, let stem = entry.stem {
                Text(examAttributedText(entry.stemMarkup ?? stem, singleLine: true))
                    .font(.system(size: 16))
                    .lineSpacing(4)
                    .foregroundColor(.primary)
                    .lineLimit(2)
                    .truncationMode(.tail)
            } else {
                Text(entry.rowStemPlaceholder)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }
}

private extension WrongBookEntry {
    var hasStem: Bool {
        !(stem ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 听力题等源数据没有文字题干时的占位提示，避免列表行整块空白。
    var rowStemPlaceholder: String {
        isListening ? "（听力题，题干为音频，点开播放并查看原文）" : "（请根据材料作答）"
    }

    var detailStemPlaceholder: String {
        isListening ? "（听力题，题干为音频，可播放本题音频并查看原文）" : "（请根据材料作答）"
    }
}

// MARK: - 错题详情：完整上下文与 AI 解析

struct WrongBookDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let entry: WrongBookEntry
    let kind: WrongBookKind

    @State private var showMaterial = false
    @State private var showAudioScript = false
    @State private var clipPlayer = ExamAudioPlayer()
    // 片段缓存只在 ExamClipPlayerView 内部观察，这里仅传引用。
    private var clipCache: ExamClipCache { ExamClipCache.shared }
    @State private var showAI = false
    @State private var aiText: String?
    @State private var aiError: String?
    @State private var aiLoading = false
    @State private var showRemoveConfirm = false
    @State private var showNote = false

    private var noteKey: String { entry.id }

    private var hasOptions: Bool { !(entry.options ?? []).isEmpty }
    private var hasAnalysis: Bool { !(entry.analysis ?? "").isEmpty }
    private var hasMaterial: Bool { !(entry.material ?? "").isEmpty }
    private var hasTranslation: Bool { !(entry.materialTranslation ?? "").isEmpty }
    /// 与练习 / 考试共用同一缓存键，三处 AI 解析结果互通。
    private var aiCacheID: String {
        "\(entry.examID ?? entry.examKey ?? ""):\(entry.questionID ?? "")"
    }

    /// 条目所属试卷（用于定位逐题听力片段包）。
    private var audioExam: ExamIndexEntry? {
        let eid = entry.examID ?? entry.examKey ?? ""
        guard !eid.isEmpty else { return nil }
        return ExamStore.shared.allExams.first {
            ($0.examID ?? "") == eid || $0.key == eid
        }
    }

    /// 听力题音频上下文：新条目直接带在条目里，旧条目回退到本机已缓存试卷解析。
    private var audioContext: ExamAudioContext? {
        if let materialID = entry.audioMaterialID, !materialID.isEmpty {
            return ExamAudioContext(materialID: materialID, subtitleHTML: entry.audioSubtitleHTML ?? "")
        }
        guard entry.isListening, let qid = entry.questionID else { return nil }
        return ExamNoteResolver.audioContext(examID: entry.examID ?? entry.examKey ?? "", questionID: qid)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                stemBlock
                if let audio = audioContext, let exam = audioExam {
                    audioBlock(exam: exam, audio: audio)
                }
                if hasMaterial || hasTranslation {
                    materialBlock
                }
                if hasOptions {
                    optionsBlock
                }
                if hasAnalysis {
                    analysisBlock
                }
                aiSection
                removeButton
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle(kind.detailTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { clipPlayer.stop() }
        .onAppear {
            if aiText == nil {
                aiText = store.cachedAIExplanation(kind: .examQuestion, id: aiCacheID)
            }
        }
        .sheet(isPresented: $showNote) {
            NoteEditorView(
                noteKey: noteKey,
                title: entry.questionNumber.map { "第 \($0) 题 · \(entry.examTitle ?? "真题题目")" } ?? (entry.examTitle ?? "真题题目"),
                subtitle: [entry.categoryTitle, entry.stem]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "),
                initialText: store.note(for: noteKey),
                initialInkData: store.noteInk(for: noteKey)
            )
        }
        .alert(kind == .favorite ? "取消收藏" : "移除错题", isPresented: $showRemoveConfirm) {
            Button(kind == .favorite ? "取消收藏" : "移除", role: .destructive) {
                if kind == .favorite {
                    store.toggleFavorite(entry)
                } else {
                    store.removeWrongBookKeepingFavorite(id: entry.id)
                }
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            if kind == .favorite {
                Text(entry.source == "收藏" ? "取消后不再显示在收藏本里。" : "取消后仍会保留在错题本里。")
            } else if entry.isFavorite ?? false {
                Text("移除后不再显示在错题本里，仍会保留在收藏本中。")
            } else {
                Text("移除后不再显示在这本错题本里。")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let tag = entry.examTag, !tag.isEmpty {
                    Text("JLPT \(tag)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.brandAccent)
                }
                if let category = entry.categoryTitle, !category.isEmpty {
                    Text(category)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                if let num = entry.questionNumber {
                    Text("第 \(num) 题")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                Button {
                    showNote = true
                } label: {
                    Image(systemName: store.hasNote(for: noteKey) ? "note.text.badge.plus" : "note.text")
                        .font(.system(size: 14))
                        .foregroundColor(store.hasNote(for: noteKey) ? Color.brandAccent : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("笔记")
                Button {
                    store.toggleFavorite(entry)
                    if kind == .favorite { dismiss() }
                } label: {
                    let fav = store.isFavorite(entry.id)
                    Label(fav ? "已收藏" : "收藏", systemImage: fav ? "star.fill" : "star")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(fav ? Color.brandAccent : .secondary)
                }
                .buttonStyle(.plain)
            }
            if let title = entry.examTitle, !title.isEmpty {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            if let section = entry.sectionTitle, !section.isEmpty {
                Text(section)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var stemBlock: some View {
        card {
            if entry.hasStem, let stem = entry.stem {
                Text(examAttributedText(entry.stemMarkup ?? stem, singleLine: true))
                    .font(.system(size: 17))
                    .lineSpacing(6)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(entry.detailStemPlaceholder)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 听力题的音频上下文：播放本题片段 + 逐句同步原文（与真题页同一播放器与片段缓存）。
    private func audioBlock(exam: ExamIndexEntry, audio: ExamAudioContext) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ExamClipPlayerView(
                exam: exam,
                materialID: audio.materialID,
                subtitleHTML: audio.subtitleHTML,
                clipCache: clipCache,
                player: clipPlayer,
                onWillPlay: {},
                showScript: $showAudioScript
            )
            .padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    /// 材料 / 译文用系统原生 DisclosureGroup，动画平滑且不触发 List 行高硬切。
    private var materialBlock: some View {
        card {
            DisclosureGroup(isExpanded: $showMaterial) {
                if hasMaterial, let material = entry.material {
                    Text(material)
                        .font(.system(size: 15))
                        .lineSpacing(6)
                        .foregroundColor(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                }
                if hasTranslation, let tr = entry.materialTranslation {
                    Text("译文")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.top, 12)
                    Text(tr)
                        .font(.system(size: 14))
                        .lineSpacing(6)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
            } label: {
                Text("材料与译文")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.primary)
            }
            .tint(.secondary)
        }
    }

    private var optionsBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("选项与答案")
            VStack(alignment: .leading, spacing: 8) {
                ForEach((entry.options ?? []).indices, id: \.self) { idx in
                    let options = entry.options ?? []
                    let isCorrect = idx == entry.correctIndex
                    let isSelectedWrong = idx == entry.selectedIndex && !isCorrect
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(idx + 1)")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(width: 16, alignment: .leading)
                        let markupSource = entry.optionsMarkup ?? options
                        let markup = idx < markupSource.count ? markupSource[idx] : options[idx]
                        Text(options[idx].isEmpty ? AttributedString("—") : examAttributedText(markup, singleLine: true))
                            .font(.system(size: 15))
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if isCorrect {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.doneGreen)
                        } else if isSelectedWrong {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.brandAccent)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isCorrect ? Color.doneGreen.opacity(0.12) : (isSelectedWrong ? Color.brandAccent.opacity(0.10) : Color.softFill)))
                }
            }
        }
    }

    private var analysisBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("解析")
            if let analysis = entry.analysis {
                card {
                    Text(analysis)
                        .font(.system(size: 15))
                        .lineSpacing(6)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// AI 解析默认收起，展开后读取缓存或生成；结果与练习 / 考试共用缓存。
    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("AI 解析")
            card {
                if !AIService.isConfigured(store.settings) {
                    NavigationLink {
                        AISettingsView()
                    } label: {
                        Label("配置 AI 释义", systemImage: "key")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                } else {
                    DisclosureGroup(isExpanded: $showAI) {
                        if let aiText {
                            VStack(alignment: .leading, spacing: 8) {
                                MarkdownContentView(source: aiText)
                                    .textSelection(.enabled)
                                Text("AI 生成，仅供参考")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, 12)
                        }
                        if let aiError {
                            Text(aiError)
                                .font(.system(size: 14))
                                .foregroundColor(.red)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 8)
                        }
                        Button {
                            generateAIExplanation()
                        } label: {
                            HStack(spacing: 8) {
                                Text(aiText == nil ? "生成 AI 解析" : "重新生成")
                                    .font(.system(size: 14, weight: .medium))
                                Spacer(minLength: 8)
                                ZStack { if aiLoading { ProgressView().controlSize(.small) } }
                                    .frame(width: 18, height: 18)
                            }
                            .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(aiLoading)
                        .padding(.top, 12)
                    } label: {
                        Text(aiText == nil ? "展开并生成解析" : "查看已生成的解析")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.primary)
                    }
                    .tint(.secondary)
                }
            }
        }
    }

    private var removeButton: some View {
        Button {
            showRemoveConfirm = true
        } label: {
            Text(kind == .favorite ? "取消收藏" : "移除这道错题")
                .font(.system(size: 15))
                .foregroundColor(.brandAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.secondary)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private func generateAIExplanation() {
        aiLoading = true
        aiError = nil
        let entry = self.entry
        let settings = store.settings
        let cacheID = self.aiCacheID
        Task {
            do {
                let result = try await AIService.explain(entry: entry, settings: settings)
                store.saveAIExplanation(kind: .examQuestion, id: cacheID, content: result)
                aiText = result
                aiLoading = false
            } catch {
                aiError = error.localizedDescription
                aiLoading = false
            }
        }
    }
}
