import SwiftUI

/// 学习工具与学习本：生词本、语法本、错题本、收藏本、笔记本，以及五十音表、句法解析。
/// 从主界面左上角进入；这些是学习内容与工具，不再放在设置页里。
struct StudyToolsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private enum Tool: String, Identifiable {
        case search
        case wordbook
        case grammarBook
        case wrongBook
        case favoriteBook
        case notes
        case kana
        case sentence

        var id: String { rawValue }
    }

    @State private var tool: Tool?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    toolRow(
                        icon: "magnifyingglass",
                        color: .brandAccent,
                        title: "全部搜索",
                        detail: "一次搜索生词、语法、错题、收藏、笔记与试卷题目"
                    ) { tool = .search }
                }

                Section("学习本") {
                    toolRow(
                        icon: "character.book.closed.fill",
                        color: .orange,
                        title: "生词本",
                        detail: "\(store.starredWords().count) 个生词"
                    ) { tool = .wordbook }
                    toolRow(
                        icon: "text.book.closed.fill",
                        color: .green,
                        title: "语法本",
                        detail: "\(store.starredGrammarCount()) 条语法"
                    ) { tool = .grammarBook }
                    toolRow(
                        icon: "bookmark.fill",
                        color: .red,
                        title: "错题本",
                        detail: "\(store.wrongBookEntries(kind: .wrong).count) 道错题"
                    ) { tool = .wrongBook }
                    toolRow(
                        icon: "star.fill",
                        color: .yellow,
                        title: "收藏本",
                        detail: "\(store.favoriteCount()) 道收藏"
                    ) { tool = .favoriteBook }
                    toolRow(
                        icon: "note.text",
                        color: .purple,
                        title: "笔记本",
                        detail: "\(store.allNotes().count) 篇笔记"
                    ) { tool = .notes }
                }

                Section("工具") {
                    toolRow(
                        icon: "a.square",
                        color: .orange,
                        title: "五十音表"
                    ) { tool = .kana }
                    toolRow(
                        icon: "text.book.closed",
                        color: .indigo,
                        title: "句法解析"
                    ) { tool = .sentence }
                }
            }
            .background(AppBackground())
            .navigationTitle("学习工具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $tool) { item in
                switch item {
                case .search: StudySearchView()
                case .wordbook: WordbookView()
                case .grammarBook: GrammarBookView()
                case .wrongBook: WrongBookView(kind: .wrong)
                case .favoriteBook: WrongBookView(kind: .favorite)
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
        detail: String? = nil,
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
