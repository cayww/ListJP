import SwiftUI

/// 从精选合集创建单词 / 语法计划：划分数量、排序与复习间隔，复用现有计划规则。
struct CollectionPlanSetupSheet: View {
    enum Kind {
        case words
        case grammar

        var title: String { self == .words ? "单词学习计划" : "语法学习计划" }
        var unit: String { self == .words ? "词" : "条" }
        var countLabel: String { self == .words ? "词单数量" : "分组数量" }
        var perListTitle: String { self == .words ? "每个词单" : "每组约" }
        var perListUnit: String { self == .words ? "词" : "条" }
        var timesTitle: String { self == .words ? "每词单学" : "每组学" }
        var groupHeader: String { self == .words ? "词单划分" : "语法分组" }
    }

    @Environment(\.dismiss) private var dismiss

    let kind: Kind
    var sourceHeader: String = "精选合集"
    let collectionName: String
    let total: Int
    let onStart: (_ listCount: Int, _ sequential: Bool, _ preset: ReviewPreset) -> Void

    @State private var listCount = 15
    @State private var sequential = false
    @State private var reviewPreset: ReviewPreset = .standard

    private var perList: Int { max(1, Int(ceil(Double(total) / Double(max(1, listCount))))) }
    private var actualLists: Int { total == 0 ? 0 : Int(ceil(Double(total) / Double(perList))) }
    private var reviewOffsets: [Int] { reviewPreset.offsets }
    private var totalDays: Int { actualLists + (reviewOffsets.max() ?? 15) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(collectionName)
                        .font(.system(size: 16, weight: .semibold))
                    Text("\(total) \(kind.unit)")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                } header: {
                    Text(sourceHeader)
                }

                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .center, spacing: 16) {
                            Picker(kind.countLabel, selection: $listCount) {
                                ForEach(Array(10...40), id: \.self) { n in
                                    Text("\(n)").tag(n)
                                }
                            }
                            .pickerStyle(.wheel)
                            .frame(width: 92, height: 110)
                            .clipped()

                            VStack(alignment: .leading, spacing: 6) {
                                summaryLine(kind == .words ? "词库共" : "语法共", "\(total) \(kind.unit)")
                                summaryLine(kind.perListTitle, "约 \(perList) \(kind.perListUnit)")
                                summaryLine("实际分为", "\(actualLists) \(kind == .words ? "个词单" : "组")")
                                summaryLine(kind.timesTitle, "\(1 + reviewOffsets.count) 次")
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
                    Text(kind.groupHeader)
                }

                Section {
                    Picker("复习间隔", selection: $reviewPreset) {
                        ForEach(ReviewPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                } header: {
                    Text("复习间隔")
                }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("开始") {
                        onStart(listCount, sequential, reviewPreset)
                        dismiss()
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .disabled(total == 0)
                }
            }
        }
        .presentationDragIndicator(.visible)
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

/// 设置页计划库行：标题 + 进度摘要 + 当前标记。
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
