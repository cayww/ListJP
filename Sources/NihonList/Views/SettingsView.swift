import SwiftUI

/// 设置首页：按「学习 / 提醒 / 词典与 AI / 发音 / 数据 / 关于」分组，常用项直接可达。
struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var audioCache = AudioCache.shared

    @State private var showWordbook = false
    @State private var showGrammarBook = false
    @State private var showWrongBook = false
    @State private var showNotes = false
    @State private var showKanaTable = false
    @State private var showSentenceAnalysis = false
    @State private var showReading = false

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
                    Button {
                        showKanaTable = true
                    } label: {
                        SettingsRow(
                            icon: "a.square",
                            color: .orange,
                            title: "五十音表",
                            detail: "平假名 / 片假名 · 点按朗读",
                            showsChevron: true
                        )
                    }
                    .foregroundColor(.primary)
                    Button {
                        showSentenceAnalysis = true
                    } label: {
                        SettingsRow(
                            icon: "text.book.closed",
                            color: .indigo,
                            title: "句子结构解析",
                            detail: "用 AI 拆解长难句主干与修饰",
                            showsChevron: true
                        )
                    }
                    .foregroundColor(.primary)
                    Button {
                        showReading = true
                    } label: {
                        SettingsRow(
                            icon: "book.pages",
                            color: .teal,
                            title: "阅读精读",
                            detail: "\(SearchIndex.allReadingPassages().count) 篇真题阅读",
                            showsChevron: true
                        )
                    }
                    .foregroundColor(.primary)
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
                    Button {
                        showNotes = true
                    } label: {
                        SettingsRow(
                            icon: "note.text",
                            color: .purple,
                            title: "笔记",
                            detail: "\(store.allNotes().count) 条笔记",
                            showsChevron: true
                        )
                    }
                    .foregroundColor(.primary)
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
                    Text("软目标：记单词与记语法每天合计掌握/复习的条目数，不影响固定学习计划。")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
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
            .sheet(isPresented: $showNotes) { NotesListView() }
            .sheet(isPresented: $showKanaTable) { KanaTableView() }
            .sheet(isPresented: $showSentenceAnalysis) { SentenceAnalysisView() }
            .sheet(isPresented: $showReading) { ReadingView() }
        }
        .presentationDragIndicator(.visible)
    }
}
