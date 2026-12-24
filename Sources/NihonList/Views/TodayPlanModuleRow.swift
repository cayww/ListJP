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


/// 今日学习计划弹层内容：主界面顶栏状态胶囊/窄屏条点按展开。
struct TodayPlanPopoverView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let plan = store.todayPlanSummary()
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("今日学习计划")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                if plan.hasTasks {
                    Text(plan.allDone ? "已完成" : "未完成")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(plan.allDone ? .doneGreen : .secondary)
                }
            }
            if let word = plan.word {
                TodayPlanModuleRow(title: "单词", module: word)
            }
            if let grammar = plan.grammar {
                TodayPlanModuleRow(title: "语法", module: grammar)
            }
            if !plan.hasTasks {
                Text("今天没有需要新学或复习的内容")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}
