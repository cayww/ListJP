import SwiftUI

/// 个人笔记编辑器：支持 Markdown，保存后即时持久化，空内容即删除笔记。
struct NoteEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let noteKey: String
    let title: String
    let subtitle: String?

    @State private var text: String
    @State private var showPreview = false

    init(noteKey: String, title: String, subtitle: String? = nil, initialText: String = "") {
        self.noteKey = noteKey
        self.title = title
        self.subtitle = subtitle
        _text = State(initialValue: initialText)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !showPreview {
                    TextEditor(text: $text)
                        .font(.system(size: 16))
                        .padding(.horizontal, 12)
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
            .background(AppBackground())
            .navigationTitle("笔记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        save()
                        dismiss()
                    } label: {
                        Label("保存", systemImage: "chevron.left")
                            .font(.system(size: 15))
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(showPreview ? "编辑" : "预览") {
                        showPreview.toggle()
                    }
                    if store.hasNote(for: noteKey) {
                        Button(role: .destructive) {
                            store.setNote("", for: noteKey)
                            text = ""
                            dismiss()
                        } label: {
                            Text("删除")
                        }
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
                    Text("支持 Markdown · 自动保存到本机")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppBackground())
            }
        }
        .presentationDragIndicator(.visible)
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

    private var allEntries: [(key: String, note: UserNote)] { store.allNotes() }

    private var filtered: [(key: String, note: UserNote)] {
        let toks = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !toks.isEmpty else { return allEntries }
        return allEntries.filter { entry in
            let text = "\(entry.note.content) \(entry.key) \(title(for: entry.key).title)".lowercased()
            return toks.allSatisfy { text.contains($0) }
        }
    }

    var body: some View {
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
                                initialText: entry.note.content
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
            let components = id.split(separator: ":").map(String.init)
            let examTitle = components.first ?? id
            return ("题目", examTitle, "真题题目笔记")
        default:
            return ("笔记", id, "")
        }
    }
}
