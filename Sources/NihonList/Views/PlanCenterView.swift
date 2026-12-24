import SwiftUI

/// 主界面「学习计划」弹层：当前计划 + 全部计划（跨标准 / 扩展库）+ 新建计划。
/// 单词设置 / 语法设置只保留显示与点击偏好，计划管理统一收在这里。
struct PlanCenterView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let subject: PlanSubject

    @State private var pendingAction: PlanCenterAction?
    @State private var showNewPlan = false

    var body: some View {
        NavigationStack {
            Form {
                currentSection
                plansSection
            }
            .readableFormWidth()
            .navigationTitle("学习计划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .settingsConfirmDialog($pendingAction) { action in
                perform(action)
                ToolHaptic.success()
            }
            .sheet(isPresented: $showNewPlan) {
                NewPlanFlowView(subject: subject, showsCancel: true) {
                    showNewPlan = false
                    dismiss()
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var currentSection: some View {
        Section {
            if let plan = currentPlan {
                SettingsInfoRow(title: "当前计划", value: currentTitle)
                SettingsInfoRow(title: "内容来源", value: currentSourceNote)
                SettingsInfoRow(title: "学习进度", value: "第 \(plan.currentDay) / \(plan.maxDay) 天")
                ProgressView(
                    value: Double(min(plan.currentDay, plan.maxDay)),
                    total: Double(max(1, plan.maxDay))
                )
                .tint(.brandAccent)
                Button("重新开始当前计划", role: .destructive) {
                    pendingAction = .restart
                }
                Button("清除当前计划", role: .destructive) {
                    pendingAction = .clear
                }
            } else {
                Text("还没有进行中的\(subject.title)计划，可在下方新建计划。")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
        } header: {
            Text("当前计划")
        }
    }

    @ViewBuilder
    private var plansSection: some View {
        Section {
            ForEach(entries) { entry in
                Button {
                    switchTo(entry.key)
                } label: {
                    PlanLibraryRow(
                        title: entry.title,
                        detail: "\(entry.subtitle) · 第 \(entry.day)/\(entry.maxDay) 天 · \(entry.count) \(subject.unit)",
                        active: entry.key == activeKey
                    )
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        pendingAction = .delete(key: entry.key, title: entry.title)
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
            Button {
                showNewPlan = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 19))
                        .foregroundColor(.brandAccent)
                    Text("新建计划")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.brandAccent)
                    Spacer(minLength: 6)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } header: {
            Text("全部计划")
        } footer: {
            Text("切换计划不会丢失进度；当前词库会自动跟随所选计划。")
        }
    }

    // MARK: - Subject dispatch

    private struct Entry: Identifiable {
        let key: String
        let title: String
        let subtitle: String
        let day: Int
        let maxDay: Int
        let count: Int
        var id: String { key }
    }

    private var currentPlan: (currentDay: Int, maxDay: Int)? {
        switch subject {
        case .words:
            guard let p = store.plan else { return nil }
            return (p.currentDay, store.maxDay(p))
        case .grammar:
            guard let p = store.grammarPlan else { return nil }
            return (p.currentDay, store.grammarMaxDay(p))
        }
    }

    private var currentTitle: String {
        switch subject {
        case .words:
            return store.activeTitle
        case .grammar:
            return store.grammarPlan.map { store.grammarPlanTitle(for: $0.config) } ?? "—"
        }
    }

    private var currentSourceNote: String {
        switch subject {
        case .words: return store.activeSourceNote
        case .grammar: return store.grammarActiveSourceNote
        }
    }

    private var activeKey: String? {
        switch subject {
        case .words: return store.activePlanKey
        case .grammar: return store.grammarActiveKey
        }
    }

    private var entries: [Entry] {
        switch subject {
        case .words:
            return store.wordPlanEntries().map {
                Entry(
                    key: $0.key,
                    title: $0.title,
                    subtitle: $0.subtitle,
                    day: $0.plan.currentDay,
                    maxDay: store.maxDay($0.plan),
                    count: $0.wordCount
                )
            }
        case .grammar:
            return store.grammarPlanEntries().map {
                Entry(
                    key: $0.key,
                    title: $0.title,
                    subtitle: $0.subtitle,
                    day: $0.plan.currentDay,
                    maxDay: store.grammarMaxDay($0.plan),
                    count: $0.pointCount
                )
            }
        }
    }

    private func switchTo(_ key: String) {
        switch subject {
        case .words:
            store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
            guard store.switchWordPlan(key: key) else { return }
        case .grammar:
            store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
            store.switchGrammarPlan(key: key)
        }
        dismiss()
    }

    private func perform(_ action: PlanCenterAction) {
        switch subject {
        case .words:
            switch action {
            case .restart: store.restartCurrentPlan()
            case .clear: store.clearCurrentPlan()
            case .delete(let key, _): store.deleteWordPlan(key: key)
            }
        case .grammar:
            switch action {
            case .restart: store.restartGrammarPlan()
            case .clear: store.clearGrammarPlan()
            case .delete(let key, _): store.deleteGrammarPlan(key: key)
            }
        }
    }
}

enum PlanCenterAction: SettingsConfirmAction {
    case restart
    case clear
    case delete(key: String, title: String)

    var id: String {
        switch self {
        case .restart: return "restart"
        case .clear: return "clear"
        case .delete(let key, _): return "delete:\(key)"
        }
    }

    var title: String {
        switch self {
        case .restart: return "重新开始当前计划？"
        case .clear: return "清除当前计划？"
        case .delete(_, let title): return "删除「\(title)」计划？"
        }
    }

    var message: String {
        switch self {
        case .restart:
            return "当前计划的打卡记录与已掌握列表会被清空，不会影响其他计划（生词本等记录保留）。"
        case .clear:
            return "当前计划会被移除，其他计划与学习记录保留；若没有其他计划，对应模式会重新选择学习内容。"
        case .delete:
            return "该计划的打卡与已掌握列表会被删除，其他计划不受影响。"
        }
    }

    var confirmLabel: String {
        switch self {
        case .restart: return "重新开始"
        case .clear: return "清除计划"
        case .delete: return "删除"
        }
    }

    var confirmRole: ButtonRole? { .destructive }
}
