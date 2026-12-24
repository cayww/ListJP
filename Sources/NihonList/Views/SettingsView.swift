import SwiftUI

/// 设置首页：按「学习 / 提醒 / 词典与 AI / 发音 / 数据 / 关于」分组，常用项直接可达。
struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var audioCache = AudioCache.shared

    @State private var showWordbook = false
    @State private var showGrammarBook = false
    @State private var showWrongBook = false

    private var enabledDictionaryCount: Int {
        store.settings.dictionaries.filter { $0.enabled }.count
    }

    /// 与「单词设置」对称：当前语法计划 + 显示模式。
    private var grammarSummary: String {
        let title: String
        if let plan = store.grammarPlan {
            title = store.grammarPlanTitle(for: plan.config)
        } else {
            let level = store.settings.grammarDefaultLevel
            title = GrammarStore.shared.levels.contains(level) ? GrammarStore.levelTitle(level) : level
        }
        return "\(title) · \(store.settings.grammarDisplayMode.title)"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("学习") {
                    NavigationLink {
                        WordSettingsView(onClose: { dismiss() })
                    } label: {
                        SettingsRow(
                            icon: "book.closed.fill",
                            color: .blue,
                            title: "单词设置",
                            detail: "\(store.activeTitle) · \(store.settings.displayMode.title)"
                        )
                    }
                    NavigationLink {
                        GrammarSettingsView(onClose: { dismiss() })
                    } label: {
                        SettingsRow(
                            icon: "character.book.closed",
                            color: .green,
                            title: "语法设置",
                            detail: grammarSummary
                        )
                    }
                    NavigationLink {
                        ExamSettingsView()
                    } label: {
                        SettingsRow(
                            icon: "headphones",
                            color: .pink,
                            title: "真题与听力",
                            detail: "N1–N5 · \(ExamStore.shared.allExams.count) 套"
                        )
                    }
                }

                Section("词本") {
                    Button {
                        showWordbook = true
                    } label: {
                        SettingsRow(
                            icon: "star.fill",
                            color: .orange,
                            title: "生词本",
                            detail: "\(store.starredWords().count) 个生词",
                            showsChevron: true
                        )
                    }
                    .foregroundColor(.primary)
                    Button {
                        showGrammarBook = true
                    } label: {
                        SettingsRow(
                            icon: "star.fill",
                            color: .green,
                            title: "语法本",
                            detail: "\(store.starredGrammarCount()) 条语法",
                            showsChevron: true
                        )
                    }
                    .foregroundColor(.primary)
                    Button {
                        showWrongBook = true
                    } label: {
                        SettingsRow(
                            icon: "bookmark.fill",
                            color: .red,
                            title: "错题本与收藏",
                            detail: "\(store.wrongBookEntries().count) 题 · \(store.favoriteCount()) 收藏",
                            showsChevron: true
                        )
                    }
                    .foregroundColor(.primary)
                }

                ReminderSettingsSection()

                Section("词典与 AI") {
                    NavigationLink {
                        DictionarySettingsView()
                    } label: {
                        SettingsRow(
                            icon: "character.book.closed.fill",
                            color: .teal,
                            title: "在线词典",
                            detail: "\(enabledDictionaryCount) 个已启用"
                        )
                    }
                    NavigationLink {
                        AISettingsView()
                    } label: {
                        SettingsRow(
                            icon: "sparkles",
                            color: .purple,
                            title: "AI 释义",
                            detail: AIService.summary(store.settings)
                        )
                    }
                }

                Section("发音") {
                    NavigationLink {
                        PronunciationSettingsView()
                    } label: {
                        SettingsRow(
                            icon: "speaker.wave.2.fill",
                            color: .red,
                            title: "发音",
                            detail: audioCache.selectedSource.name
                        )
                    }
                }

                Section("数据") {
                    NavigationLink {
                        DataSettingsView(onClose: { dismiss() })
                    } label: {
                        SettingsRow(
                            icon: "externaldrive.fill",
                            color: .gray,
                            title: "备份与重置"
                        )
                    }
                }

                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        SettingsRow(
                            icon: "info.circle.fill",
                            color: .indigo,
                            title: "关于",
                            detail: "NihonList"
                        )
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showWordbook) { WordbookView() }
            .sheet(isPresented: $showGrammarBook) { GrammarBookView() }
            .sheet(isPresented: $showWrongBook) { WrongBookView() }
        }
        .presentationDragIndicator(.visible)
    }
}
