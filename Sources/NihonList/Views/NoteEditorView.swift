import SwiftUI

/// 个人笔记编辑器：支持 Markdown，离开页面或点「返回」即自动保存，空内容即删除笔记。
struct NoteEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let noteKey: String
    let title: String
    let subtitle: String?
    /// 由 NavigationLink 推入时由外层 NavigationStack 提供导航栏，避免嵌套 NavigationStack。
    let embeddedInNavigation: Bool

    @State private var text: String
    @State private var showPreview = false
    @State private var showDeleteConfirm = false

    init(noteKey: String, title: String, subtitle: String? = nil, initialText: String = "", embeddedInNavigation: Bool = false) {
        self.noteKey = noteKey
        self.title = title
        self.subtitle = subtitle
        self.embeddedInNavigation = embeddedInNavigation
        _text = State(initialValue: initialText)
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
            if !showPreview {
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
        .navigationTitle("笔记")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    save()
                    dismiss()
                } label: {
                    Label("返回", systemImage: "chevron.left")
                        .font(.system(size: 15))
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(showPreview ? "编辑" : "预览") {
                    showPreview.toggle()
                }
                if store.hasNote(for: noteKey) {
                    Menu {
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
            }
        }
        .safeAreaInset(edge: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Text("支持 Markdown · 离开时自动保存")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppBackground())
        }
        .alert("删除笔记", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                store.setNote("", for: noteKey)
                text = ""
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后不可恢复。")
        }
    }

    private func save() {
        store.setNote(text, for: noteKey)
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
            let text = "\(entry.note.content) \(entry.key) \(info.title) \(info.kind)".lowercased()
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
                        Text("在单词、语法或错题详情页点「笔记」即可记录，支持 Markdown。")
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
                                    Spacer(minLength: 8)
                                }
                                Text(entry.note.content)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .background(AppBackground())
            .navigationTitle("笔记")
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
            var comps = id.split(separator: ":").map(String.init)
            // 兼容旧键名 exam:exam:<examID>:<questionID>
            if comps.first == "exam", comps.count > 1 { comps.removeFirst() }
            let examID = comps.first ?? id
            let exam = ExamStore.shared.allExams.first { ($0.examID ?? "") == examID }
            return ("真题", exam?.title ?? "真题题目", "题目笔记")
        default:
            return ("笔记", id, "")
        }
    }
}
