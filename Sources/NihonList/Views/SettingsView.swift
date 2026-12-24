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

    private var todayLearnedCount: Int {
        let rec = store.record(key: AppStore.dayKey())
        return (rec?.learned ?? 0) + (rec?.reviewed ?? 0)
            + (rec?.grammarLearned ?? 0) + (rec?.grammarReviewed ?? 0)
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

                Section("每日学习目标") {
                    Picker("每天学习", selection: Binding(
                        get: { store.settings.dailyGoal },
                        set: { value in store.updateSettings { $0.dailyGoalCount = value } }
                    )) {
                        ForEach([0, 10, 20, 30, 50, 100], id: \.self) { n in
                            Text(n == 0 ? "不设置" : "\(n) 个 / 天").tag(n)
                        }
                    }
                    if store.settings.dailyGoal > 0 {
                        let done = todayLearnedCount
                        let goal = store.settings.dailyGoal
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("今日进度：\(done) / \(goal) 个")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                Spacer(minLength: 0)
                                Text(done >= goal ? "已达成" : "\(max(0, goal - done)) 个待完成")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(done >= goal ? Color.brandAccent : .secondary)
                            }
                            ProgressView(value: Double(min(done, goal)), total: Double(goal))
                                .tint(.brandAccent)
                        }
                        .padding(.vertical, 4)
                    }
                    Text("每天新学与复习的单词、语法条数合计，不会改动原有学习计划。")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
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
