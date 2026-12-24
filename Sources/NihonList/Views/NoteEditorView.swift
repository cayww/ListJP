import SwiftUI

/// 个人笔记编辑器：支持 Markdown 文字与 Apple Pencil 手写两种模式，离开页面或点「返回」自动保存；
/// 文字与手写都为空时删除笔记。
struct NoteEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let noteKey: String
    let title: String
    let subtitle: String?
    /// 由 NavigationLink 推入时由外层 NavigationStack 提供导航栏，避免嵌套 NavigationStack。
    let embeddedInNavigation: Bool

    @State private var text: String
    @StateObject private var ink: NoteInkStore
    @State private var mode: NoteEditMode
    @State private var showPreview = false
    @State private var showDeleteConfirm = false
    @State private var showClearInkConfirm = false
    @State private var isDeleted = false

    init(
        noteKey: String,
        title: String,
        subtitle: String? = nil,
        initialText: String = "",
        initialInkData: Data = Data(),
        embeddedInNavigation: Bool = false
    ) {
        self.noteKey = noteKey
        self.title = title
        self.subtitle = subtitle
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

    var body: some View {
        Group {
            if embeddedInNavigation {
                content
            } else {
                NavigationStack { content }
            }
        }
        .onDisappear { save() }
        .presentationDragIndicator(.visible)
    }

    private var content: some View {
        VStack(spacing: 0) {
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

    private var editorHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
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

    var body: some View {
        let allEntries = store.allNotes()
        let toks = SearchIndex.tokens(from: query)
        let filtered: [(key: String, note: UserNote)] = toks.isEmpty ? allEntries : allEntries.filter { entry in
            let info = title(for: entry.key)
            let inkTag = entry.note.hasInk ? "手写" : ""
            let text = "\(entry.note.content) \(inkTag) \(entry.key) \(info.title) \(info.subtitle) \(info.kind)".lowercased()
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
