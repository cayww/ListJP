import SwiftUI

/// 设置首页：只保留设置项，按「学习 / 每日计划提醒 / 词典与 AI / 发音 / 数据 / 关于」分组。
/// 生词本、语法本、错题本、收藏本、笔记本与学习工具入口在「学习工具」页；今日学习计划在主界面顶栏。
struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MotionDefaults.animationsEnabledKey) private var animationsEnabled = true

    private var enabledDictionaryCount: Int {
        store.settings.dictionaries.filter { $0.enabled }.count
    }

    private var learningDataSummary: String {
        "\(store.starredWords().count) 词 · \(store.wrongBookEntries().count) 题 · \(store.allNotes().count) 篇"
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
                            detail: store.settings.displayMode.title
                        )
                    }
                    NavigationLink {
                        GrammarSettingsView(onClose: { dismiss() })
                    } label: {
                        IconRow(
                            icon: "character.book.closed",
                            color: .green,
                            title: "语法设置",
                            detail: store.settings.grammarDisplayMode.title
                        )
                    }
                }

                Section {
                    Toggle("界面动画", isOn: $animationsEnabled)
                        .onChange(of: animationsEnabled) { _, _ in
                            ToolHaptic.tap()
                        }
                } header: {
                    Text("显示")
                } footer: {
                    Text("关闭后页面转场、按压反馈、进度与答题动画会直接完成；五十音笔顺等学习演示不受影响。")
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
                            detail: "系统 TTS 语速"
                        )
                    }
                }

                Section("数据") {
                    NavigationLink {
                        StorageSettingsView()
                    } label: {
                        IconRow(
                            icon: "internaldrive",
                            color: .pink,
                            title: "存储空间",
                            detail: StorageSettingsView.totalCachedText
                        )
                    }
                    NavigationLink {
                        LearningDataSettingsView()
                    } label: {
                        IconRow(
                            icon: "books.vertical.fill",
                            color: .orange,
                            title: "学习数据",
                            detail: learningDataSummary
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
            .background(AppBackground())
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
