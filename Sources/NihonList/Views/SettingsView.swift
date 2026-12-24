import SwiftUI

/// 设置首页：只保留设置项，按「学习 / 每日目标 / 提醒 / 词典与 AI / 发音 / 数据 / 关于」分组。
/// 生词本、语法本、错题本、笔记与五十音表等学习内容入口在「学习工具」页。
struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var audioCache = AudioCache.shared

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
                        IconRow(
                            icon: "book.closed.fill",
                            color: .blue,
                            title: "单词设置",
                            detail: "\(store.activeTitle) · \(store.settings.displayMode.title)"
                        )
                    }
                    NavigationLink {
                        GrammarSettingsView(onClose: { dismiss() })
                    } label: {
                        IconRow(
                            icon: "character.book.closed",
                            color: .green,
                            title: "语法设置",
                            detail: grammarSummary
                        )
                    }
                }

                Section("今日学习计划") {
                    let plan = store.todayPlanSummary()
                    if let word = plan.word {
                        TodayPlanModuleRow(title: "单词", module: word)
                    }
                    if let grammar = plan.grammar {
                        TodayPlanModuleRow(title: "语法", module: grammar)
                    }
                    if !plan.hasTasks {
                        Text("今天没有需要新学或复习的内容")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                }

                ReminderSettingsSection()

                Section("词典与 AI") {
                    NavigationLink {
                        DictionarySettingsView()
                    } label: {
                        IconRow(
                            icon: "character.book.closed.fill",
                            color: .teal,
                            title: "在线词典",
                            detail: "\(enabledDictionaryCount) 个已启用"
                        )
                    }
                    NavigationLink {
                        AISettingsView()
                    } label: {
                        IconRow(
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
                        IconRow(
                            icon: "speaker.wave.2.fill",
                            color: .red,
                            title: "发音",
                            detail: audioCache.selectedSource.name
                        )
                    }
                }

                Section("数据") {
                    NavigationLink {
                        ExamSettingsView()
                    } label: {
                        IconRow(
                            icon: "headphones",
                            color: .pink,
                            title: "真题与听力",
                            detail: "音频与缓存 · \(ExamStore.shared.allExams.count) 套"
                        )
                    }
                    NavigationLink {
                        DataSettingsView(onClose: { dismiss() })
                    } label: {
                        IconRow(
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
                        IconRow(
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
        }
        .presentationDragIndicator(.visible)
    }
}
