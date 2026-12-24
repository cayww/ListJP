import SwiftUI

/// 记语法设置：当前计划、计划库、新建计划（JLPT）、精选合集、显示、点击行为与学习记录清理。
struct GrammarSettingsView: View {
    @EnvironmentObject var store: AppStore
    var onClose: (() -> Void)? = nil

    @State private var pendingAction: GrammarSettingsAction?
    @State private var pendingSource: PlanSource?
    @State private var collectionsExpanded = false

    private var settings: AppSettings { store.settings }

    private var activeJLPTLevel: String? { store.grammarActiveLevel }

    private enum PlanSource: Identifiable {
        case level(String)
        case collection(GrammarCollection)

        var id: String {
            switch self {
            case .level(let lv): return "level:\(lv)"
            case .collection(let collection): return "collection:\(collection.id)"
            }
        }

        var title: String {
            switch self {
            case .level(let lv): return GrammarStore.levelTitle(lv)
            case .collection(let collection): return collection.name
            }
        }

        var header: String {
            switch self {
            case .level: return "语法库"
            case .collection: return "精选合集"
            }
        }

        var total: Int {
            switch self {
            case .level(let lv): return GrammarStore.shared.points(level: lv).count
            case .collection(let collection): return GrammarStore.shared.points(ids: collection.ids).count
            }
        }
    }

    var body: some View {
        Form {
            Section {
                if let plan = store.grammarPlan {
                    SettingsInfoRow(title: "当前计划", value: store.grammarPlanTitle(for: plan.config))
                    SettingsInfoRow(title: "学习进度", value: "第 \(plan.currentDay) / \(store.grammarMaxDay(plan)) 天")
                    Button("重新开始当前计划", role: .destructive) {
                        pendingAction = .restartPlan
                    }
                    Button("清除当前计划", role: .destructive) {
                        pendingAction = .clearPlan
                    }
                } else {
                    Text("当前没有进行中的计划，可在下方选择语法库或合集开始。")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("语法计划")
            }

            let entries = store.grammarPlanEntries()
            if !entries.isEmpty {
                Section {
                    ForEach(entries) { entry in
                        Button {
                            store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
                            store.switchGrammarPlan(key: entry.key)
                            onClose?()
                        } label: {
                            PlanLibraryRow(
                                title: entry.title,
                                detail: "第 \(entry.plan.currentDay)/\(store.grammarMaxDay(entry.plan)) 天 · \(entry.pointCount) 条语法",
                                active: store.grammarActiveKey == entry.key
                            )
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                pendingAction = .deletePlan(key: entry.key, title: entry.title)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    Text("计划库")
                }
            }

            Section("语法库版本") {
                ForEach(GrammarLibrary.allCases) { lib in
                    Button {
                        guard lib != store.grammarLibrary else { return }
                        store.selectGrammarLibrary(lib)
                        onClose?()
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lib.title)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.primary)
                                Text(lib.detail)
                                    .font(.system(size: 15))
                                    .foregroundColor(.secondary)
                            }
                            Spacer(minLength: 6)
                            Image(systemName: store.grammarLibrary == lib ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundColor(store.grammarLibrary == lib ? .brandAccent : Color.secondary.opacity(0.35))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("新建计划") {
                Menu {
                    ForEach(GrammarStore.shared.levels, id: \.self) { lv in
                        Button {
                            selectLevel(lv)
                        } label: {
                            if store.grammarPlan(forKey: store.grammarLevelKey(lv)) != nil && store.grammarActiveKey == store.grammarLevelKey(lv) {
                                Label("\(GrammarStore.levelTitle(lv))（\(GrammarStore.shared.points(level: lv).count) 条）", systemImage: "checkmark")
                            } else {
                                Text("\(GrammarStore.levelTitle(lv))（\(GrammarStore.shared.points(level: lv).count) 条）")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "character.book.closed")
                            .font(.system(size: 16))
                            .foregroundColor(.brandAccent)
                        Text("语法库")
                            .font(.system(size: 16))
                            .foregroundColor(.primary)
                        Spacer(minLength: 6)
                        Text(activeJLPTLevel.map { "\(GrammarStore.levelTitle($0)) · 切换或新建" } ?? "选择级别")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    .contentShape(Rectangle())
                }
            }

            Section {
                if collectionsExpanded {
                    ForEach(GrammarStore.shared.collections) { collection in
                        let plan = store.grammarPlan(forCollection: collection.id)
                        let active = plan != nil && store.grammarActiveKey == store.grammarCollectionKey(collection.id)
                        Button {
                            selectCollection(collection)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(collection.name)
                                        .font(.system(size: 16))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text(plan.map { "第 \($0.currentDay) 天 · \(collection.ids.count) 条语法" } ?? "\(collection.ids.count) 条语法")
                                        .font(.system(size: 13))
                                        .foregroundColor(.secondary)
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
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                SettingsDisclosureHeader(
                    title: "精选合集",
                    summary: "\(GrammarStore.shared.collections.count) 个",
                    isExpanded: $collectionsExpanded
                )
            }

            Section {
                Picker("显示模式", selection: Binding(
                    get: { settings.grammarDisplayMode },
                    set: { value in
                        store.updateSettings { $0.grammarDisplayModeRaw = value.rawValue }
                    }
                )) {
                    ForEach(DisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            } header: {
                Text("显示")
            }

            Section {
                Picker("点击语法行", selection: Binding(
                    get: { settings.grammarTapBehavior },
                    set: { value in
                        store.updateSettings { $0.grammarTapBehaviorRaw = value.rawValue }
                    }
                )) {
                    ForEach(GrammarTapBehavior.allCases) { behavior in
                        Text(behavior.title).tag(behavior)
                    }
                }
            } header: {
                Text("语法行点击")
            }

            Section("学习记录") {
                SettingsInfoRow(title: "已掌握", value: "\(store.masteredGrammarCount()) / \(GrammarStore.shared.items.count)")
                SettingsInfoRow(title: "语法本", value: "\(store.starredGrammarCount()) 条")
                Button("清除掌握与语法本记录", role: .destructive) {
                    pendingAction = .clearRecords
                }
                .disabled(store.masteredGrammarCount() == 0 && store.starredGrammarCount() == 0)
            }
        }
        .navigationTitle("语法设置")
        .navigationBarTitleDisplayMode(.inline)
        .settingsConfirmDialog($pendingAction) { action in
            switch action {
            case .restartPlan:
                store.restartGrammarPlan()
            case .clearPlan:
                store.clearGrammarPlan()
            case .clearRecords:
                store.clearGrammarProgress()
            case .deletePlan(let key, _):
                store.deleteGrammarPlan(key: key)
            }
            ToolHaptic.success()
        }
        .sheet(item: $pendingSource) { source in
            CollectionPlanSetupSheet(
                kind: .grammar,
                sourceHeader: source.header,
                collectionName: source.title,
                total: source.total
            ) { listCount, sequential, preset in
                store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
                switch source {
                case .level(let lv):
                    _ = store.startGrammarPlan(
                        level: lv,
                        totalLists: listCount,
                        sequential: sequential,
                        reviewOffsets: preset.offsets
                    )
                case .collection(let collection):
                    _ = store.startGrammarCollectionPlan(
                        collectionID: collection.id,
                        totalLists: listCount,
                        sequential: sequential,
                        reviewOffsets: preset.offsets
                    )
                }
                pendingSource = nil
                onClose?()
            }
        }
    }

    private func selectLevel(_ lv: String) {
        store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
        let key = store.grammarLevelKey(lv)
        if store.grammarPlan(forKey: key) != nil {
            store.switchGrammarPlan(key: key)
            onClose?()
        } else {
            pendingSource = .level(lv)
        }
    }

    private func selectCollection(_ collection: GrammarCollection) {
        store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
        let key = store.grammarCollectionKey(collection.id)
        if store.grammarPlan(forKey: key) != nil {
            store.switchGrammarPlan(key: key)
            onClose?()
        } else {
            pendingSource = .collection(collection)
        }
    }
}

enum GrammarSettingsAction: SettingsConfirmAction {
    case restartPlan
    case clearPlan
    case clearRecords
    case deletePlan(key: String, title: String)

    var id: String {
        switch self {
        case .restartPlan: return "restartPlan"
        case .clearPlan: return "clearPlan"
        case .clearRecords: return "clearRecords"
        case .deletePlan(let key, _): return "deletePlan:\(key)"
        }
    }

    var title: String {
        switch self {
        case .restartPlan: return "重新开始当前计划？"
        case .clearPlan: return "清除当前计划？"
        case .clearRecords: return "清除掌握与语法本记录？"
        case .deletePlan(_, let title): return "删除「\(title)」计划？"
        }
    }

    var message: String {
        switch self {
        case .restartPlan:
            return "当前计划的每日打卡进度会被清空，语法分组会重新生成，不会影响其他计划（掌握与语法本记录保留）。"
        case .clearPlan:
            return "当前计划会被移除，其他计划与学习记录保留；若没有其他计划，返回「记语法」时重新选择级别或合集。"
        case .clearRecords:
            return "已掌握标记与语法本记录会被清空，语法计划与内容不受影响。"
        case .deletePlan:
            return "该计划的打卡进度会被删除，其他计划不受影响。"
        }
    }

    var confirmLabel: String {
        switch self {
        case .restartPlan: return "重新开始"
        case .clearPlan: return "清除计划"
        case .clearRecords: return "清除"
        case .deletePlan: return "删除"
        }
    }

    var confirmRole: ButtonRole? { .destructive }
}
