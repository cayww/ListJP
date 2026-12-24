import SwiftUI

/// 今日学习计划单模块行：完成标记、任务组进度、当日新学与复习量。
struct TodayPlanModuleRow: View {
    let title: String
    let module: TodayPlanModule

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: module.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(module.isDone ? .doneGreen : .secondary)
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                Text("\(module.doneTasks) / \(module.totalTasks) 组")
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(module.isDone ? .doneGreen : .secondary)
            }
            Text(module.itemsText)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
            ProgressView(value: module.progress)
                .tint(module.isDone ? .doneGreen : .brandAccent)
        }
        .padding(.vertical, 2)
    }
}
