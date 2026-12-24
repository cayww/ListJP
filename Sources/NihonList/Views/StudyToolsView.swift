import SwiftUI

/// 学习工具与词本：生词本、语法本、错题本与收藏、笔记，以及五十音表、句子结构解析。
/// 从主界面左上角进入；这些是学习内容与工具，不再放在设置页里。
struct StudyToolsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private enum Tool: String, Identifiable {
        case wordbook
        case grammarBook
        case wrongBook
        case notes
        case kana
        case sentence

        var id: String { rawValue }
    }

    @State private var tool: Tool?

    var body: some View {
        NavigationStack {
            List {
                Section("词本") {
                    toolRow(
                        icon: "star.fill",
                        color: .orange,
                        title: "生词本",
                        detail: "\(store.starredWords().count) 个生词"
                    ) { tool = .wordbook }
                    toolRow(
                        icon: "star.fill",
                        color: .green,
                        title: "语法本",
                        detail: "\(store.starredGrammarCount()) 条语法"
                    ) { tool = .grammarBook }
                    toolRow(
                        icon: "bookmark.fill",
                        color: .red,
                        title: "错题本与收藏",
                        detail: "错题 \(store.wrongBookEntries(filter: .wrong).count) · 收藏 \(store.favoriteCount())"
                    ) { tool = .wrongBook }
                    toolRow(
                        icon: "note.text",
                        color: .purple,
                        title: "笔记",
                        detail: "\(store.allNotes().count) 条笔记"
                    ) { tool = .notes }
                }

                Section("工具") {
                    toolRow(
                        icon: "a.square",
                        color: .orange,
                        title: "五十音表",
                        detail: "平假名 / 片假名 · 点按朗读"
                    ) { tool = .kana }
                    toolRow(
                        icon: "text.book.closed",
                        color: .indigo,
                        title: "句子结构解析",
                        detail: "用 AI 拆解长难句主干与修饰"
                    ) { tool = .sentence }
                }
            }
            .navigationTitle("学习工具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $tool) { item in
                switch item {
                case .wordbook: WordbookView()
                case .grammarBook: GrammarBookView()
                case .wrongBook: WrongBookView()
                case .notes: NotesListView()
                case .kana: KanaTableView()
                case .sentence: SentenceAnalysisView()
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func toolRow(
        icon: String,
        color: Color,
        title: String,
        detail: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            IconRow(
                icon: icon,
                color: color,
                title: title,
                detail: detail,
                showsChevron: true
            )
        }
        .foregroundColor(.primary)
    }
}
