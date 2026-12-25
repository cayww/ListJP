import SwiftUI

/// 个人笔记编辑器：支持 Markdown 文字与 Apple Pencil 手写两种模式，离开页面或点「返回」自动保存；
/// 文字与手写都为空时删除笔记。
struct NoteEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let noteKey: String
    let title: String
    let subtitle: String?
    /// 从题目卡片进入时带入当前选择的选项，供上下文标出作答。
    let selectedOverride: Int?
    /// 由 NavigationLink 推入时由外层 NavigationStack 提供导航栏，避免嵌套 NavigationStack。
    let embeddedInNavigation: Bool

    @State private var text: String
    @StateObject private var ink: NoteInkStore
    @State private var mode: NoteEditMode
    @State private var showPreview = false
    @State private var showDeleteConfirm = false
    @State private var showClearInkConfirm = false
    @State private var isDeleted = false
    @State private var contextExpanded = true
    @State private var showContextMaterial = false
    @State private var showContextAnalysis = false
    /// 题目上下文内容的实际高度：用来把展开区限制在可用高度内并改为内部滚动，顶部「收起」始终固定可见。
    @State private var contextContentHeight: CGFloat = 0
    @State private var showAudioScript = false
    @State private var clipPlayer = ExamAudioPlayer()
    @ObservedObject private var clipCache = ExamClipCache.shared

    init(
        noteKey: String,
        title: String,
        subtitle: String? = nil,
        initialText: String = "",
        initialInkData: Data = Data(),
        selectedOverride: Int? = nil,
        embeddedInNavigation: Bool = false
    ) {
        self.noteKey = noteKey
        self.title = title
        self.subtitle = subtitle
        self.selectedOverride = selectedOverride
        self.embeddedInNavigation = embeddedInNavigation
        _text = State(initialValue: initialText)
        _ink = StateObject(wrappedValue: NoteInkStore(data: initialInkData))
        // 只有手写的笔记直接进入手写模式，方便继续写。
        let hasText = !initialText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        _mode = State(initialValue: hasText || initialInkData.isEmpty ? .text : .ink)
    }

    private var hasAnyContent: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !ink.isEmpty
    }

    private var questionContext: ExamNoteContext? {
        ExamNoteResolver.resolveContext(
            noteKey: noteKey,
            store: store,
            selectedOverride: selectedOverride
        )
    }

    private var displayTitle: String {
        if let ctx = questionContext {
            return ctx.questionNumber.map { "\(ctx.examTitle) · 第 \($0) 题" } ?? ctx.examTitle
        }
        return title
    }

    private var displaySubtitle: String? {
        if let ctx = questionContext {
            let parts = [ctx.examTag.map { "JLPT \($0)" }, ctx.categoryTitle]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            if !parts.isEmpty { return parts.joined(separator: " · ") }
        }
        return subtitle
    }

    var body: some View {
        Group {
            if embeddedInNavigation {
                content
            } else {
                NavigationStack { content }
            }
        }
        .onDisappear {
            save()
            clipPlayer.stop()
        }
        .presentationDragIndicator(.visible)
    }

    private var content: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                if let ctx = questionContext {
                    questionContextCard(ctx, maxContentHeight: contextMaxHeight(for: geo.size.height))
                }
                editorArea
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
        .navigationTitle("笔记本")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if mode == .text {
                    Button(showPreview ? "编辑" : "预览") {
                        showPreview.toggle()
                    }
                }
                if hasAnyContent || store.hasNote(for: noteKey) {
                    Menu {
                        if !ink.isEmpty {
                            Button(role: .destructive) {
                                showClearInkConfirm = true
                            } label: {
                                Label("清空手写", systemImage: "eraser")
                            }
                        }
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("删除笔记", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("更多")
                }
                Button("完成") {
                    save()
                    dismiss()
                }
            }
        }
        .safeAreaInset(edge: .top) {
            editorHeader
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .ink { showPreview = false }
        }
        .alert("清空手写", isPresented: $showClearInkConfirm) {
            Button("清空", role: .destructive) {
                ink.clear()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除这条笔记里的全部手写笔迹，文字不受影响。")
        }
        .alert("删除笔记", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                deleteNote()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后不可恢复。")
        }
    }

    /// 题目上下文最多占可用高度的 42%（下限 180、上限 420），长听力原文 / 材料只在卡片内部滚动。
    private func contextMaxHeight(for availableHeight: CGFloat) -> CGFloat {
        min(max(availableHeight * 0.42, 180), 420)
    }

    @ViewBuilder
    private var editorArea: some View {
        if mode == .ink {
            inkCanvas
        } else if !showPreview {
            TextEditor(text: $text)
                .font(.system(size: 16))
                .padding(.horizontal, 12)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("（暂无笔记）")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    } else {
                        MarkdownContentView(source: text)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var editorHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    if let subtitle = displaySubtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                Picker("编辑方式", selection: $mode) {
                    ForEach(NoteEditMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 124)
            }
            Text(mode == .text ? "支持 Markdown · 离开时自动保存" : "手写 · 离开时自动保存")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppBackground())
    }

    // MARK: - 题目上下文（像错题详情一样带题干、材料、选项与解析）

    private var audioExam: ExamIndexEntry? {
        guard let parsed = ExamNoteResolver.parseKey(noteKey) else { return nil }
        return ExamStore.shared.allExams.first {
            ($0.examID ?? "") == parsed.examID || $0.key == parsed.examID
        }
    }

    private func audioContext(for ctx: ExamNoteContext) -> (exam: ExamIndexEntry, materialID: String, subtitleHTML: String)? {
        guard ctx.isListening,
              let materialID = ctx.audioMaterialID, !materialID.isEmpty,
              let exam = audioExam else { return nil }
        return (exam, materialID, ctx.audioSubtitleHTML ?? "")
    }

    /// 「题目」卡片：标题栏固定在上方，「收起 / 展开」始终可点；
    /// 展开后的长内容（听力原文、译文、选项、解析）限制高度并在卡片内滚动，不再把按钮顶出屏幕。
    private func questionContextCard(_ ctx: ExamNoteContext, maxContentHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    contextExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                    Text("题目")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)
                    Spacer(minLength: 8)
                    Text(contextExpanded ? "收起" : "展开")
                        .font(.system(size: 13))
                        .foregroundColor(.brandAccent)
                    Image(systemName: contextExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if contextExpanded {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        if let audio = audioContext(for: ctx) {
                            ExamClipPlayerView(
                                exam: audio.exam,
                                materialID: audio.materialID,
                                subtitleHTML: audio.subtitleHTML,
                                clipCache: clipCache,
                                player: clipPlayer,
                                onWillPlay: {},
                                showScript: $showAudioScript
                            )
                            .padding(.horizontal, -10)
                        }
                        contextStem(ctx)
                        if let material = ctx.material, !material.isEmpty {
                            contextMaterial(ctx, material: material)
                        } else if let tr = ctx.materialTranslation, !tr.isEmpty {
                            contextMaterial(ctx, material: nil)
                        }
                        if !ctx.options.isEmpty {
                            contextOptions(ctx)
                        }
                        if let analysis = ctx.analysis, !analysis.isEmpty {
                            DisclosureGroup(isExpanded: $showContextAnalysis) {
                                Text(analysis)
                                    .font(.system(size: 14))
                                    .lineSpacing(4)
                                    .foregroundColor(.secondary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 8)
                            } label: {
                                Text("解析")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.primary)
                            }
                            .tint(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: ContextContentHeightKey.self, value: proxy.size.height)
                        }
                    )
                }
                .frame(height: min(max(contextContentHeight, 1), maxContentHeight))
                .onPreferenceChange(ContextContentHeightKey.self) { newHeight in
                    contextContentHeight = newHeight
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private func contextStem(_ ctx: ExamNoteContext) -> some View {
        let trimmed = ctx.stem.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            Text(ctx.isListening ? "（听力题，题干为音频，原文见材料与译文）" : "（请根据材料作答）")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
        } else {
            Text(examAttributedText(ctx.stemMarkup ?? trimmed, singleLine: true))
                .font(.system(size: 15))
                .lineSpacing(4)
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func contextMaterial(_ ctx: ExamNoteContext, material: String?) -> some View {
        DisclosureGroup(isExpanded: $showContextMaterial) {
            VStack(alignment: .leading, spacing: 8) {
                if let material, !material.isEmpty {
                    Text(material)
                        .font(.system(size: 14))
                        .lineSpacing(5)
                        .foregroundColor(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let tr = ctx.materialTranslation, !tr.isEmpty {
                    Text("译文")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    Text(tr)
                        .font(.system(size: 13))
                        .lineSpacing(5)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 8)
        } label: {
            Text("材料与译文")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.primary)
        }
        .tint(.secondary)
    }

    private func contextOptions(_ ctx: ExamNoteContext) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(ctx.options.indices, id: \.self) { idx in
                let isCorrect = idx == ctx.correctIndex
                let isSelectedWrong = idx == ctx.selectedIndex && !isCorrect
                let markupSource = ctx.optionsMarkup
                let markup = idx < markupSource.count ? markupSource[idx] : ctx.options[idx]
                HStack(alignment: .top, spacing: 8) {
                    Text("\(idx + 1)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 16, alignment: .leading)
                    Text(ctx.options[idx].isEmpty ? AttributedString("—") : examAttributedText(markup, singleLine: true))
                        .font(.system(size: 14))
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if isCorrect {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.doneGreen)
                    } else if isSelectedWrong {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.brandAccent)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isCorrect ? Color.doneGreen.opacity(0.12) : (isSelectedWrong ? Color.brandAccent.opacity(0.10) : Color.softFill)))
            }
        }
    }

    private var inkCanvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
            HandwritingCanvasView(ink: ink)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func save() {
        guard !isDeleted else { return }
        ink.syncFromCanvas()
        store.setNote(text, inkData: ink.data.isEmpty ? nil : ink.data, for: noteKey)
    }

    private func deleteNote() {
        isDeleted = true
        store.setNote("", inkData: nil, for: noteKey)
        text = ""
        dismiss()
    }
}

/// 记录「题目」上下文展开内容的实际高度，用于把外层滚动区限制在可用高度内。
private struct ContextContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private enum NoteEditMode: String, CaseIterable, Identifiable {
    case text
    case ink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: return "文字"
        case .ink: return "手写"
        }
    }
}

/// 笔记列表：汇总所有单词 / 语法 / 题目笔记，支持搜索并跳转编辑。
struct NotesListView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var settledQuery = ""

    var body: some View {
        let allEntries = store.allNotes()
        let toks = SearchIndex.tokens(from: settledQuery)
        let filtered: [(key: String, note: UserNote)] = toks.isEmpty ? allEntries : allEntries.filter { entry in
            let info = title(for: entry.key)
            let inkTag = entry.note.hasInk ? "手写" : ""
            let text = SearchTextNormalizer.normalize("\(entry.note.content) \(inkTag) \(entry.key) \(info.title) \(info.subtitle) \(info.kind)")
            return toks.allSatisfy { text.contains($0) }
        }

        NavigationStack {
            List {
                if filtered.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "note.text")
                            .font(.system(size: 30))
                            .foregroundColor(.secondary)
                        Text(allEntries.isEmpty ? "还没有笔记" : "没有匹配的笔记")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        Text("在单词、语法或题目上点「笔记」即可记录，支持文字与手写。")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(filtered, id: \.key) { entry in
                        let info = title(for: entry.key)
                        NavigationLink {
                            NoteEditorView(
                                noteKey: entry.key,
                                title: info.title,
                                subtitle: info.subtitle,
                                initialText: entry.note.content,
                                initialInkData: entry.note.inkData ?? Data(),
                                embeddedInNavigation: true
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(info.kind)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.brandAccent)
                                    Text(info.title)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    if entry.note.hasInk {
                                        Image(systemName: "pencil.tip")
                                            .font(.system(size: 12))
                                            .foregroundColor(.secondary)
                                            .accessibilityLabel("含手写")
                                    }
                                    Spacer(minLength: 8)
                                }
                                if info.kind == "真题", !info.subtitle.isEmpty {
                                    Text(info.subtitle)
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                        .lineLimit(2)
                                }
                                if entry.note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text("手写笔记")
                                        .font(.system(size: 13))
                                        .foregroundColor(.secondary)
                                } else {
                                    Text(entry.note.content)
                                        .font(.system(size: 13))
                                        .foregroundColor(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .background(AppBackground())
            .navigationTitle("笔记本")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜索笔记")
            .onDebouncedSearch(query) { value in settledQuery = value }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func title(for key: String) -> (kind: String, title: String, subtitle: String) {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts.first ?? ""
        let id = parts.count > 1 ? parts[1] : ""
        switch kind {
        case "word":
            let w = VocabStore.shared.wordInAnyLibrary(id)
            return ("单词", w?.w ?? id, w?.m ?? "")
        case "grammar":
            let g = GrammarStore.shared.point(id: id)
            return ("语法", g?.pattern ?? id, g?.displayMeaning ?? "")
        case "exam":
            if let info = ExamNoteResolver.resolve(noteKey: key, store: store) {
                let title = info.questionNumber.map { "第 \($0) 题 · \(info.examTitle)" } ?? info.examTitle
                let subtitle = [info.categoryTitle, info.stem]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                return ("真题", title, subtitle)
            }
            return ("真题", "真题题目", "")
        default:
            return ("笔记", id, "")
        }
    }
}
