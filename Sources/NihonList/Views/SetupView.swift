import SwiftUI

/// 首次进入引导：选择要学的内容（单词 / 语法）、内容来源与分组设置，底部「开始学习」一次创建计划。
struct SetupView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var setupAnimation: Animation? {
        appAnimationsEnabled ? (reduceMotion ? MotionSpec.quick : MotionSpec.screen) : nil
    }

    /// 记录用户是否在首次引导里选择了「跳过」：跳过时不创建计划，直接进入主界面。
    static let skippedKey = AppStore.setupSkippedKey
    @AppStorage(SetupView.skippedKey) private var setupSkipped = false

    @State private var wordEnabled = true
    @State private var grammarEnabled = false

    @State private var wordSource: PlanSourceOption? = nil
    @State private var grammarSource: PlanSourceOption? = nil
    @State private var wordListCount = 15
    @State private var wordSequential = false
    @State private var wordReviewPreset: ReviewPreset = .standard
    @State private var grammarListCount = 15
    @State private var grammarSequential = false
    @State private var grammarReviewPreset: ReviewPreset = .standard

    @State private var showWordPicker = false
    @State private var showGrammarPicker = false

    private var canStart: Bool { wordEnabled || grammarEnabled }

    private var effectiveWordSource: PlanSourceOption {
        wordSource ?? PlanSourceCatalog.wordSource(for: .n5, library: .standard)
    }

    private var effectiveGrammarSource: PlanSourceOption {
        grammarSource ?? PlanSourceCatalog.grammarSource(level: "N5", library: .standard)
    }

    private var canStartNow: Bool {
        guard canStart else { return false }
        if wordEnabled && effectiveWordSource.total == 0 { return false }
        if grammarEnabled && effectiveGrammarSource.total == 0 { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("基于艾宾浩斯遗忘曲线：把单词和语法拆成小组，在记忆后的第 1、2、4、7、15 天安排复习，赶在遗忘前及时巩固。")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }

                Section {
                    Toggle("记单词", isOn: $wordEnabled)
                    Toggle("记语法", isOn: $grammarEnabled)
                } header: {
                    Text("学习内容")
                }

                if wordEnabled {
                    Section("单词内容") {
                        sourceRow(effectiveWordSource) { showWordPicker = true }
                    }
                    PlanConfigSections(
                        subject: .words,
                        total: effectiveWordSource.total,
                        listCount: $wordListCount,
                        sequential: $wordSequential,
                        reviewPreset: $wordReviewPreset,
                        reviewHeader: grammarEnabled ? "单词复习间隔" : "复习间隔"
                    )
                }

                if grammarEnabled {
                    Section("语法内容") {
                        sourceRow(effectiveGrammarSource) { showGrammarPicker = true }
                    }
                    PlanConfigSections(
                        subject: .grammar,
                        total: effectiveGrammarSource.total,
                        listCount: $grammarListCount,
                        sequential: $grammarSequential,
                        reviewPreset: $grammarReviewPreset,
                        reviewHeader: wordEnabled ? "语法复习间隔" : "复习间隔"
                    )
                }
            }
            .readableFormWidth()
            .navigationTitle("NihonList")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("跳过") {
                        skip()
                    }
                    .font(.system(size: 16, weight: .medium))
                    .accessibilityHint("不创建学习计划，直接进入 App")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Divider()
                    Button {
                        start()
                    } label: {
                        Text("开始学习")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canStartNow ? Color.accentFill : Color.secondary.opacity(0.4))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canStartNow)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: 700)
                    .frame(maxWidth: .infinity)
                    .background(.bar)
                }
            }
        }
        .sheet(isPresented: $showWordPicker) {
            PlanSourcePickerSheet(
                subject: .words,
                initialExtended: effectiveWordSource.extended
            ) { option in
                wordSource = option
            }
        }
        .sheet(isPresented: $showGrammarPicker) {
            PlanSourcePickerSheet(
                subject: .grammar,
                initialExtended: effectiveGrammarSource.extended
            ) { option in
                grammarSource = option
            }
        }
    }

    private func sourceRow(_ source: PlanSourceOption, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(source.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text("\(source.note) · \(source.countText)")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text("更改")
                    .font(.system(size: 15))
                    .foregroundColor(.brandAccent)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 跳过首次配置：不建立任何计划，之后可在「单词 / 语法」页或学习计划入口再创建。
    private func skip() {
        ToolHaptic.tap()
        withAnimation(setupAnimation) {
            setupSkipped = true
        }
    }

    private func start() {
        guard canStartNow else { return }
        setupSkipped = false
        let wordOn = wordEnabled
        let grammarOn = grammarEnabled
        withAnimation(setupAnimation) {
            if wordOn {
                _ = store.startPlan(
                    from: effectiveWordSource,
                    totalLists: wordListCount,
                    sequential: wordSequential,
                    reviewOffsets: wordReviewPreset.offsets
                )
            }
            if grammarOn {
                _ = store.startPlan(
                    from: effectiveGrammarSource,
                    totalLists: grammarListCount,
                    sequential: grammarSequential,
                    reviewOffsets: grammarReviewPreset.offsets
                )
            }
        }
        store.updateSettings { $0.studyModeRaw = (wordOn ? StudyMode.words : .grammar).rawValue }
        ToolHaptic.success()
    }
}
