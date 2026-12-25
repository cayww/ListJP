import SwiftUI

/// 新建计划第一步：先选内容库（标准 / 扩展），再选 JLPT 级别或词书 / 精选合集。
/// 标准库、扩展库、词书与精选合集都作为同一层「内容来源」呈现，不再分散在多个设置分组里。
struct PlanSourcePickerView: View {
    let subject: PlanSubject
    var onSelect: (PlanSourceOption) -> Void

    @State private var extended: Bool
    @State private var query = ""
    @State private var settledQuery = ""

    init(subject: PlanSubject, initialExtended: Bool, onSelect: @escaping (PlanSourceOption) -> Void) {
        self.subject = subject
        self.onSelect = onSelect
        _extended = State(initialValue: initialExtended)
    }

    private var allSources: [PlanSourceOption] {
        PlanSourceCatalog.sources(for: subject, extended: extended)
    }

    private func matches(_ option: PlanSourceOption, tokens: [String]) -> Bool {
        guard !tokens.isEmpty else { return true }
        let text = SearchTextNormalizer.normalize("\(option.title) \(option.note) \(option.summary)")
        return tokens.allSatisfy { text.contains($0) }
    }

    private var levelSources: [PlanSourceOption] {
        let tokens = SearchIndex.tokens(from: settledQuery)
        return allSources.filter { option in
            guard case .level = option.kind else { return false }
            return matches(option, tokens: tokens)
        }
    }

    private var collectionSources: [PlanSourceOption] {
        let tokens = SearchIndex.tokens(from: settledQuery)
        return allSources.filter { option in
            guard case .collection = option.kind else { return false }
            return matches(option, tokens: tokens)
        }
    }

    var body: some View {
        List {
            Section {
                Picker("内容库", selection: $extended) {
                    Text("标准").tag(false)
                    Text("扩展").tag(true)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("内容库")
            } footer: {
                Text(extended
                     ? "扩展库收录更全：JLPT 分级、绿宝书 / 白宝书等扩展词书与全部合集。"
                     : "标准库为精校版：JLPT N5–N1 分级与开源精选合集。")
            }

            if levelSources.isEmpty && collectionSources.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 28))
                            .foregroundColor(.secondary)
                        Text("没有找到匹配的内容")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .listRowSeparator(.hidden)
                }
            } else {
                if !levelSources.isEmpty {
                    Section("JLPT 级别") {
                        ForEach(levelSources) { option in
                            row(option)
                        }
                    }
                }
                if !collectionSources.isEmpty {
                    Section("\(subject.collectionSectionTitle) · \(collectionSources.count)") {
                        ForEach(collectionSources) { option in
                            row(option)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: subject == .words ? "搜索级别、词书或合集" : "搜索级别或语法合集"
        )
        .onDebouncedSearch(query) { value in settledQuery = value }
    }

    private func row(_ option: PlanSourceOption) -> some View {
        Button {
            onSelect(option)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(option.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text("\(option.note) · \(option.countText)")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(option.total == 0)
    }
}

/// 新建计划第二步：确认内容来源，设置分组数量、正序 / 乱序与复习间隔，然后开始。
struct PlanConfigView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let source: PlanSourceOption
    var onStarted: (() -> Void)? = nil

    @State private var listCount = 15
    @State private var sequential = false
    @State private var reviewPreset: ReviewPreset = .standard
    @State private var showCheckedInDialog = false

    var body: some View {
        Form {
            Section("学习内容") {
                VStack(alignment: .leading, spacing: 5) {
                    Text(source.title)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.primary)
                    Text("\(source.note) · \(source.countText)")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                    if !source.summary.isEmpty {
                        Text(source.summary)
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(.vertical, 2)
            }

            PlanConfigSections(
                subject: source.subject,
                total: source.total,
                listCount: $listCount,
                sequential: $sequential,
                reviewPreset: $reviewPreset
            )
        }
        .readableFormWidth()
        .navigationTitle("计划设置")
        .navigationBarTitleDisplayMode(.inline)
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
                                .fill(source.total == 0 ? Color.secondary.opacity(0.4) : Color.accentFill)
                        )
                }
                .buttonStyle(.plain)
                .disabled(source.total == 0)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
        }
        .confirmationDialog(
            "今天已完成打卡",
            isPresented: $showCheckedInDialog,
            titleVisibility: .visible
        ) {
            Button("明天开始（推荐）") { startPlan(deferToTomorrow: true) }
            Button("今天先学新计划") { startPlan(deferToTomorrow: false) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("今天的打卡记录会保留。新计划要从明天开始，还是今天就开始学？")
        }
    }

    private func start() {
        if store.hasCheckedInToday(for: source.subject) {
            showCheckedInDialog = true
        } else {
            startPlan(deferToTomorrow: false)
        }
    }

    private func startPlan(deferToTomorrow: Bool) {
        let ok = store.startPlan(
            from: source,
            totalLists: listCount,
            sequential: sequential,
            reviewOffsets: reviewPreset.offsets,
            deferToTomorrow: deferToTomorrow
        )
        guard ok else { return }
        ToolHaptic.success()
        if let onStarted {
            onStarted()
        } else {
            dismiss()
        }
    }
}

/// 可嵌入 Form 的计划配置分组：数量 wheel + 划分摘要 + 排序版本，以及复习间隔。
struct PlanConfigSections: View {
    let subject: PlanSubject
    let total: Int
    @Binding var listCount: Int
    @Binding var sequential: Bool
    @Binding var reviewPreset: ReviewPreset
    var reviewHeader: String = "复习间隔"

    private var perList: Int { max(1, Int(ceil(Double(total) / Double(max(1, listCount))))) }
    private var actualLists: Int { total == 0 ? 0 : Int(ceil(Double(total) / Double(perList))) }
    private var reviewOffsets: [Int] { reviewPreset.offsets }
    private var totalDays: Int { actualLists + (reviewOffsets.max() ?? 15) }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 16) {
                    Picker(subject.countLabel, selection: $listCount) {
                        ForEach(Array(10...40), id: \.self) { n in
                            Text("\(n)").tag(n)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 92, height: 110)
                    .clipped()

                    VStack(alignment: .leading, spacing: 6) {
                        summaryLine(subject.totalTitle, "\(total) \(subject.unit)")
                        summaryLine(subject.perListTitle, "约 \(perList) \(subject.unit)")
                        summaryLine("实际分为", "\(actualLists) \(subject.groupUnit)")
                        summaryLine(subject.timesTitle, "\(1 + reviewOffsets.count) 次")
                        summaryLine("计划天数", "\(totalDays) 天")
                    }
                    Spacer(minLength: 0)
                }

                Divider()

                Picker("排序版本", selection: $sequential) {
                    Text("乱序版").tag(false)
                    Text("正序版").tag(true)
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, 4)
        } header: {
            Text(subject.groupHeader)
        }

        Section {
            Picker("复习间隔", selection: $reviewPreset) {
                ForEach(ReviewPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
        } header: {
            Text(reviewHeader)
        }
    }

    private func summaryLine(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.primary)
        }
    }
}

/// 首次引导 / 局部设置中弹出的来源选择 sheet。
struct PlanSourcePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let subject: PlanSubject
    let initialExtended: Bool
    var onSelect: (PlanSourceOption) -> Void

    var body: some View {
        NavigationStack {
            PlanSourcePickerView(subject: subject, initialExtended: initialExtended) { option in
                onSelect(option)
                dismiss()
            }
            .navigationTitle("选择\(subject.title)内容")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

/// 设置页「新建计划」的完整流程：来源选择 → 计划设置 → 开始学习。
struct NewPlanFlowView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let subject: PlanSubject
    var showsCancel: Bool = true
    var onFinished: (() -> Void)? = nil

    @State private var path: [PlanSourceOption] = []

    private var initiallyExtended: Bool {
        switch subject {
        case .words: return store.vocabLibrary == .extended
        case .grammar: return store.grammarLibrary == .extended
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            PlanSourcePickerView(subject: subject, initialExtended: initiallyExtended) { option in
                path.append(option)
            }
            .navigationTitle(subject.newPlanTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsCancel {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }
                    }
                }
            }
            .navigationDestination(for: PlanSourceOption.self) { option in
                PlanConfigView(source: option) {
                    onFinished?()
                    if showsCancel { dismiss() }
                }
            }
        }
    }
}

/// 从合集 / 词书详情页直接进入计划设置（已有明确来源，跳过来源选择）。
struct PlanConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    let source: PlanSourceOption
    var onStarted: () -> Void

    var body: some View {
        NavigationStack {
            PlanConfigView(source: source) {
                onStarted()
                dismiss()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

/// 计划库行：标题 + 来源/进度摘要 + 当前标记。
struct PlanLibraryRow: View {
    let title: String
    let detail: String
    let active: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if active {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 19))
                    .foregroundColor(.brandAccent)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

enum ReviewPreset: Int, CaseIterable, Identifiable {
    case standard
    case compact
    case fast

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .standard: return "标准（1/2/4/7/15 天）"
        case .compact: return "紧凑（1/2/4/7 天）"
        case .fast: return "快速（1/3/7 天）"
        }
    }

    var shortTitle: String {
        switch self {
        case .standard: return "标准"
        case .compact: return "紧凑"
        case .fast: return "快速"
        }
    }

    /// 相对初次记忆的天数（倒序，复习列按此顺序显示）。
    var offsets: [Int] {
        switch self {
        case .standard: return [15, 7, 4, 2, 1]
        case .compact: return [7, 4, 2, 1]
        case .fast: return [7, 3, 1]
        }
    }
}
