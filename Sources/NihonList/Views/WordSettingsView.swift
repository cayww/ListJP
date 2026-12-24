import SwiftUI

/// 单词设置：当前计划、计划库、新建计划（JLPT / 自定义词单 / 精选合集）、显示与点击行为、学习记录。
struct WordSettingsView: View {
    @EnvironmentObject var store: AppStore
    let onClose: () -> Void

    @State private var pendingAction: WordSettingsAction?
    @State private var pendingLevel: JLPTLevel?
    @State private var collectionToStart: VocabCollection?
    @State private var collectionsExpanded = false

    private var settings: AppSettings { store.settings }

    var body: some View {
        Form {
            Section {
                if let plan = store.plan {
                    SettingsInfoRow(title: "当前计划", value: store.activeTitle)
                    SettingsInfoRow(title: "学习进度", value: "第 \(plan.currentDay) / \(store.maxDay(plan)) 天")
                    Button("重新开始当前计划", role: .destructive) {
                        pendingAction = .restartPlan
                    }
                    Button("清除当前计划", role: .destructive) {
                        pendingAction = .clearPlan
                    }
                } else {
                    Text("当前没有进行中的计划，可在下方选择词库或合集开始。")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("单词计划")
            }

            let entries = store.wordPlanEntries()
            if !entries.isEmpty {
                Section {
                    ForEach(entries) { entry in
                        Button {
                            store.switchWordPlan(key: entry.key)
                            onClose()
                        } label: {
                            PlanLibraryRow(
                                title: entry.title,
                                detail: "第 \(entry.plan.currentDay)/\(store.maxDay(entry.plan)) 天 · \(entry.wordCount) 词",
                                active: store.activePlanKey == entry.key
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

            Section("词库版本") {
                ForEach(VocabLibrary.allCases) { lib in
                    Button {
                        guard lib != store.vocabLibrary else { return }
                        store.selectVocabLibrary(lib)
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
                            Image(systemName: store.vocabLibrary == lib ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundColor(store.vocabLibrary == lib ? .brandAccent : Color.secondary.opacity(0.35))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("新建计划") {
                Menu {
                    ForEach(store.vocabLibrary.levels) { lv in
                        Button {
                            selectLevel(lv)
                        } label: {
                            if store.activeLevel == lv {
                                Label("\(lv.title)（\(lv.wordCount) 词）", systemImage: "checkmark")
                            } else {
                                Text("\(lv.title)（\(lv.wordCount) 词）")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "book")
                            .font(.system(size: 16))
                            .foregroundColor(.brandAccent)
                        Text("词库")
                            .font(.system(size: 16))
                            .foregroundColor(.primary)
                        Spacer(minLength: 6)
                        Text(store.activeLevel.map { "\($0.title) · 切换或新建" } ?? "选择级别")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    .contentShape(Rectangle())
                }
            }

            CustomDeckSection(selectedDeckID: store.activeDeckID) { deck in
                store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
                if store.plan(forDeck: deck.id) != nil {
                    store.switchDeck(deck.id)
                } else {
                    store.prepareDeck(deck.id)
                }
                onClose()
            }

            Section {
                if collectionsExpanded {
                    ForEach(VocabStore.shared.collections) { collection in
                        let plan = store.plan(forCollection: collection.id)
                        let active = store.activeCollectionID == collection.id && plan != nil
                        Button {
                            handleCollection(collection)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(collection.name)
                                        .font(.system(size: 16))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text(plan.map { "第 \($0.currentDay) 天 · \(collection.ids.count) 词" } ?? "\(collection.ids.count) 词")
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
                    summary: "\(VocabStore.shared.collections.count) 个",
                    isExpanded: $collectionsExpanded
                )
            }

            Section {
                Picker("显示模式", selection: Binding(
                    get: { settings.displayMode },
                    set: { v in store.updateSettings { $0.displayMode = v } }
                )) {
                    ForEach(DisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                if settings.displayMode != .bilingual {
                    Picker("单语样式", selection: Binding(
                        get: { settings.singleStyle },
                        set: { v in store.updateSettings { $0.singleStyle = v } }
                    )) {
                        ForEach(SingleStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                }
            } header: {
                Text("显示")
            }

            Section {
                Picker("点击单词行", selection: Binding(
                    get: { settings.tapBehavior },
                    set: { v in store.updateSettings { $0.tapBehavior = v } }
                )) {
                    ForEach(TapBehavior.allCases) { b in
                        Text(b.title).tag(b)
                    }
                }
            } header: {
                Text("单词行点击")
            }

            Section("学习记录") {
                SettingsInfoRow(title: "已掌握", value: "\(store.knownWordIDs().count) / \(VocabStore.shared.words.count)")
                SettingsInfoRow(title: "生词本", value: "\(store.starredWords().count) 个生词")
                Button("清除掌握与生词本记录", role: .destructive) {
                    pendingAction = .clearRecords
                }
                .disabled(store.knownWordIDs().isEmpty && store.starredWords().isEmpty)
            }
        }
        .navigationTitle("单词设置")
        .navigationBarTitleDisplayMode(.inline)
        .settingsConfirmDialog($pendingAction) { action in
            switch action {
            case .restartPlan:
                store.restartCurrentPlan()
                onClose()
            case .clearPlan:
                store.clearCurrentPlan()
            case .clearRecords:
                store.clearWordRecords()
            case .deletePlan(let key, _):
                store.deleteWordPlan(key: key)
            }
            ToolHaptic.success()
        }
        .sheet(item: $pendingLevel) { lv in
            CollectionPlanSetupSheet(
                kind: .words,
                sourceHeader: "词库",
                collectionName: lv.title,
                total: VocabStore.shared.words(for: lv).count
            ) { listCount, sequential, preset in
                store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
                _ = store.startPlan(
                    level: lv,
                    totalLists: listCount,
                    sequential: sequential,
                    reviewOffsets: preset.offsets
                )
                pendingLevel = nil
                onClose()
            }
        }
        .sheet(item: $collectionToStart) { collection in
            CollectionPlanSetupSheet(
                kind: .words,
                collectionName: collection.name,
                total: VocabStore.shared.words(in: collection).count
            ) { listCount, sequential, preset in
                store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
                _ = store.startCollectionPlan(
                    collectionID: collection.id,
                    totalLists: listCount,
                    sequential: sequential,
                    reviewOffsets: preset.offsets
                )
                collectionToStart = nil
                onClose()
            }
        }
    }

    private func selectLevel(_ lv: JLPTLevel) {
        store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
        if store.plan(for: lv) != nil {
            store.switchLevel(lv)
            onClose()
        } else {
            pendingLevel = lv
        }
    }

    private func handleCollection(_ collection: VocabCollection) {
        if store.plan(forCollection: collection.id) != nil {
            store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
            store.switchCollection(collection.id)
            onClose()
        } else {
            collectionToStart = collection
        }
    }
}

enum WordSettingsAction: SettingsConfirmAction {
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
        case .clearRecords: return "清除掌握与生词本记录？"
        case .deletePlan(_, let title): return "删除「\(title)」计划？"
        }
    }

    var message: String {
        switch self {
        case .restartPlan:
            return "当前计划的打卡记录与已掌握列表会被清空，不会影响其他计划（生词本保留）。"
        case .clearPlan:
            return "当前计划会被移除，其他计划与学习记录保留；若没有其他计划，返回「记单词」时重新选择词库。"
        case .clearRecords:
            return "已掌握列表、不会程度与生词本（含手动添加的单词）会被清空，学习计划与打卡记录不受影响。"
        case .deletePlan:
            return "该计划的打卡与已掌握列表会被删除，其他计划不受影响。"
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
