import SwiftUI

/// 学习数据：管理并单独清除生词本、语法本、错题本、收藏本、笔记本、答题记录与掌握记录。
struct LearningDataSettingsView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var progress = ExamProgressStore.shared

    @State private var pendingAction: LearningDataAction?

    private var knownWordCount: Int { store.knownWordIDs().count }
    private var wordbookCount: Int { store.starredWords().count }
    private var masteredGrammarCount: Int { store.masteredGrammarCount() }
    private var grammarBookCount: Int { store.starredGrammarCount() }
    private var wrongCount: Int { store.wrongBookEntries(kind: .wrong).count }
    private var favoriteCount: Int { store.wrongBookEntries(kind: .favorite).count }
    private var noteCount: Int { store.allNotes().count }

    var body: some View {
        Form {
            Section("单词") {
                DataClearRow(title: "已掌握单词", value: "\(knownWordCount) 词", disabled: knownWordCount == 0) {
                    pendingAction = .masteredWords
                }
                DataClearRow(title: "生词本", value: "\(wordbookCount) 词", disabled: wordbookCount == 0) {
                    pendingAction = .wordbook
                }
            }

            Section("语法") {
                DataClearRow(title: "已掌握语法", value: "\(masteredGrammarCount) 条", disabled: masteredGrammarCount == 0) {
                    pendingAction = .masteredGrammar
                }
                DataClearRow(title: "语法本", value: "\(grammarBookCount) 条", disabled: grammarBookCount == 0) {
                    pendingAction = .grammarBook
                }
            }

            Section("题目") {
                DataClearRow(title: "错题本", value: "\(wrongCount) 道", disabled: wrongCount == 0) {
                    pendingAction = .wrongBook
                }
                DataClearRow(title: "收藏本", value: "\(favoriteCount) 道", disabled: favoriteCount == 0) {
                    pendingAction = .favorites
                }
                DataClearRow(title: "答题记录", value: "\(progress.totalAnswered) 题", disabled: progress.totalAnswered == 0) {
                    pendingAction = .answers
                }
            }

            Section("笔记") {
                DataClearRow(title: "笔记本", value: "\(noteCount) 篇", disabled: noteCount == 0) {
                    pendingAction = .notes
                }
            }
        }
        .navigationTitle("学习数据")
        .navigationBarTitleDisplayMode(.inline)
        .readableFormWidth()
        .settingsConfirmDialog($pendingAction) { action in
            switch action {
            case .masteredWords: store.clearMasteredWords()
            case .wordbook: store.clearWordbook()
            case .masteredGrammar: store.clearMasteredGrammar()
            case .grammarBook: store.clearGrammarBook()
            case .wrongBook: store.clearWrongBookOnly()
            case .favorites: store.clearFavoritesOnly()
            case .answers: progress.resetAll()
            case .notes: store.clearAllNotes()
            }
            ToolHaptic.success()
        }
    }
}

/// 学习数据行：标题 + 数量 + 单独清除按钮。
private struct DataClearRow: View {
    let title: String
    let value: String
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 16))
                .foregroundColor(.primary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 15))
                .foregroundColor(.secondary)
                .monospacedDigit()
            Button("清除", action: action)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(disabled ? Color.secondary.opacity(0.4) : .brandAccent)
                .buttonStyle(.plain)
                .disabled(disabled)
                .padding(.leading, 6)
        }
        .padding(.vertical, 2)
    }
}

enum LearningDataAction: SettingsConfirmAction {
    case masteredWords
    case wordbook
    case masteredGrammar
    case grammarBook
    case wrongBook
    case favorites
    case answers
    case notes

    var id: String {
        switch self {
        case .masteredWords: return "masteredWords"
        case .wordbook: return "wordbook"
        case .masteredGrammar: return "masteredGrammar"
        case .grammarBook: return "grammarBook"
        case .wrongBook: return "wrongBook"
        case .favorites: return "favorites"
        case .answers: return "answers"
        case .notes: return "notes"
        }
    }

    var title: String {
        switch self {
        case .masteredWords: return "清除已掌握单词记录？"
        case .wordbook: return "清空生词本？"
        case .masteredGrammar: return "清除已掌握语法记录？"
        case .grammarBook: return "清空语法本？"
        case .wrongBook: return "清空错题本？"
        case .favorites: return "清空收藏本？"
        case .answers: return "清除答题记录？"
        case .notes: return "清空笔记本？"
        }
    }

    var message: String {
        switch self {
        case .masteredWords:
            return "各计划中标记为已掌握的单词会恢复为待学习，生词本与计划进度不受影响。"
        case .wordbook:
            return "全部星标单词、改写过的释义与手动添加的单词会被移除，已掌握记录不受影响。"
        case .masteredGrammar:
            return "标记为已掌握的语法会恢复为待学习，语法本与不熟次数不受影响。"
        case .grammarBook:
            return "语法本中的全部星标语法会被取消，掌握记录与不熟次数不受影响。"
        case .wrongBook:
            return "手动加入的错题会被清除；同时被收藏的题目会保留在收藏本。"
        case .favorites:
            return "全部收藏标记会被取消，错题本中的错题保留。"
        case .answers:
            return "练习与模考的作答统计会被清空，错题本与收藏本不受影响。"
        case .notes:
            return "所有文字与手写笔记会被永久删除，且无法恢复。"
        }
    }

    var confirmLabel: String { "清除" }

    var confirmRole: ButtonRole? { .destructive }
}
