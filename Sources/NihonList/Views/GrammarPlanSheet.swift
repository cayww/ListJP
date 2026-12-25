import SwiftUI

/// 语法复习计划表：行 = 第 N 天，列 = 记忆 + 复习1…；绿色对勾表示已打卡，蓝色日期可点击跳转。
struct GrammarPlanSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var showStats = false

    private let dayColWidth: CGFloat = 54
    private let cellWidth: CGFloat = 50

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                Divider()
                if let p = store.grammarPlan {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(1...store.grammarMaxDay(p), id: \.self) { day in
                                row(day: day)
                                Divider()
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 16)
                    }
                }
            }
            .background(AppBackground())
            .navigationTitle("语法复习计划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("统计") { showStats = true }
                }
            }
            .sheet(isPresented: $showStats) { StatsView(initialScope: .grammar) }
        }
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        let p = store.grammarPlan
        let maxDay = p.map { store.grammarMaxDay($0) } ?? 0
        let offsets = p?.config.effectiveReviewOffsets ?? PlanConfig.defaultReviewOffsets
        return VStack(spacing: 5) {
            Text(store.grammarPlanSummary())
                .font(.system(size: 16, weight: .semibold))
                .multilineTextAlignment(.center)
            Text("已打卡 \(store.grammarCompletedDayCount()) / \(maxDay) 天")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
            HStack(spacing: 0) {
                Text("").frame(width: dayColWidth)
                Text("记忆").frame(width: cellWidth)
                ForEach(offsets.indices, id: \.self) { idx in
                    Text("复习\(idx + 1)").frame(width: cellWidth)
                }
            }
            .font(.system(size: 13))
            .foregroundColor(.secondary)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func row(day: Int) -> some View {
        let tasks = store.grammarTasks(forDay: day)
        let learn = tasks.first(where: { $0.kind == .learn })
        let reviews = tasks.filter { $0.kind == .review }
        let canJump = store.grammarCanJump(to: day)
        let isViewing = store.grammarViewDay == day
        let isCurrent = store.grammarPlan?.currentDay == day
        let offsets = store.grammarPlan?.config.effectiveReviewOffsets ?? PlanConfig.defaultReviewOffsets

        HStack(spacing: 0) {
            Button {
                store.grammarJump(to: day)
                dismiss()
            } label: {
                Text("第 \(day) 天")
                    .font(.system(size: 12, weight: (isViewing || isCurrent) ? .semibold : .regular))
                    .foregroundColor(canJump ? .brandBlue : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: dayColWidth, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canJump)

            cell(learn)
            ForEach(offsets.indices, id: \.self) { idx in
                cell(idx < reviews.count ? reviews[idx] : nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowBackground(isViewing: isViewing, isCurrent: isCurrent))
    }

    private func rowBackground(isViewing: Bool, isCurrent: Bool) -> Color {
        if isViewing { return Color.brandBlue.opacity(0.10) }
        if isCurrent { return Color.brandBlue.opacity(0.05) }
        return Color.clear
    }

    @ViewBuilder
    private func cell(_ task: GrammarTask?) -> some View {
        if let task = task {
            HStack(spacing: 2) {
                Text(task.displayName)
                    .font(.system(size: 12))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if task.done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.doneGreen)
                }
            }
            .frame(width: cellWidth, height: 34)
        } else {
            Color.clear
                .frame(width: cellWidth, height: 34)
        }
    }
}
