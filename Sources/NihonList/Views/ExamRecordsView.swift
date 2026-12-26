import SwiftUI

/// 考试记录与成绩统计：每次交卷的得分、用时与各板块正确率，以及历史汇总。
struct ExamRecordsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var showClearConfirm = false
    @State private var showHistory = false

    private var records: [ExamRecord] { store.examRecords() }

    private var totalCorrect: Int { records.reduce(0) { $0 + $1.correct } }
    private var totalAnswered: Int { records.reduce(0) { $0 + $1.answered } }
    private var totalQuestions: Int { records.reduce(0) { $0 + $1.total } }
    private var bestScore: Int { records.map(\.score).max() ?? 0 }
    private var averageScore: Int {
        records.isEmpty ? 0 : Int((Double(records.reduce(0) { $0 + $1.score }) / Double(records.count)).rounded())
    }

    /// 跨所有考试的板块汇总。
    private var categoryTotals: [(category: ExamCategory, correct: Int, answered: Int, total: Int)] {
        var merged: [String: ExamCategoryStat] = [:]
        for r in records {
            for (key, stat) in r.categoryStats {
                var acc = merged[key] ?? ExamCategoryStat(correct: 0, answered: 0, total: 0)
                acc.correct += stat.correct
                acc.answered += stat.answered
                acc.total += stat.total
                merged[key] = acc
            }
        }
        return ExamCategory.allCases.compactMap { cat in
            guard let s = merged[cat.rawValue], s.total > 0 else { return nil }
            return (cat, s.correct, s.answered, s.total)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if records.isEmpty {
                    VStack(spacing: 16) {
                        HStack(spacing: 12) {
                            placeholderStatTile(title: "考试次数")
                            placeholderStatTile(title: "平均得分")
                            placeholderStatTile(title: "最高得分")
                        }
                        VStack(spacing: 8) {
                            Image(systemName: "chart.bar.doc.horizontal")
                                .font(.system(size: 26))
                                .foregroundColor(.secondary)
                            Text("暂无成绩统计")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .listRowSeparator(.hidden)
                } else {
                    Section {
                        HStack(spacing: 12) {
                            statTile(title: "考试次数", value: "\(records.count)")
                            statTile(title: "平均得分", value: "\(averageScore)")
                            statTile(title: "最高得分", value: "\(bestScore)")
                        }
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                        HStack(spacing: 8) {
                            Text("累计答对 \(totalCorrect) / \(totalQuestions) 题 · 作答正确率 \(totalAnswered > 0 ? Int((Double(totalCorrect) / Double(totalAnswered) * 100).rounded()) : 0)%")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                            Spacer(minLength: 0)
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 12, trailing: 16))
                    }

                    if !categoryTotals.isEmpty {
                        Section("各板块正确率") {
                            ForEach(categoryTotals, id: \.category) { row in
                                categoryRow(
                                    title: row.category.title,
                                    icon: row.category.icon,
                                    correct: row.correct,
                                    answered: row.answered,
                                    total: row.total
                                )
                            }
                        }
                    }

                    Section {
                        Button("清空考试记录", role: .destructive) {
                            showClearConfirm = true
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .background(AppBackground())
            .navigationTitle("真题成绩")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !records.isEmpty {
                        Button {
                            showHistory = true
                        } label: {
                            Label("考试记录", systemImage: "clock.arrow.circlepath")
                        }
                        .accessibilityLabel("考试记录")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showHistory) {
                ExamHistoryView()
            }
            .alert("清空考试记录", isPresented: $showClearConfirm) {
                Button("清空", role: .destructive) {
                    store.clearExamRecords()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将删除全部历史成绩与板块统计，错题本与收藏本不受影响。")
            }
        }
    }

    private func placeholderStatTile(title: String) -> some View {
        VStack(spacing: 4) {
            Text("—")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.secondary.opacity(0.55))
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.softFill))
    }

    private func statTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.brandAccent)
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
    }

    private func categoryRow(title: String, icon: String, correct: Int, answered: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundColor(.brandAccent)
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                Text(answered > 0 ? "\(Int((Double(correct) / Double(answered) * 100).rounded()))%" : "—")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.brandAccent)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15)).frame(height: 6)
                    Capsule().fill(Color.brandAccent)
                        .frame(width: geo.size.width * (answered > 0 ? Double(correct) / Double(answered) : 0), height: 6)
                }
            }
            .frame(height: 6)
            Text("答对 \(correct) / 作答 \(answered) / 共 \(total) 题")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private struct ExamHistoryView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private var records: [ExamRecord] { store.examRecords() }

    var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    ContentUnavailableView(
                        "考试记录为空",
                        systemImage: "clock.arrow.circlepath"
                    )
                } else {
                    List {
                        ForEach(records) { record in
                            NavigationLink {
                                ExamRecordDetailView(record: record)
                            } label: {
                                ExamRecordRow(record: record)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .navigationTitle("考试记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

private struct ExamRecordRow: View {
    let record: ExamRecord

    var body: some View {
        HStack(spacing: 12) {
            Text(record.examTag ?? "JLPT")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.brandAccent)
                .frame(width: 40, height: 40)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.brandAccent.opacity(0.5), lineWidth: 1)
                )
            VStack(alignment: .leading, spacing: 4) {
                Text(record.examTitle)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text("\(dateText) · \(durationText) · 答 \(record.answered)/\(record.total)")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            Text("\(record.score)")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.brandAccent)
        }
        .padding(.vertical, 2)
    }

    private var dateText: String {
        Self.dateFormatter.string(from: record.finishedAt)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    private var durationText: String {
        "\(max(1, Int(ceil(Double(record.elapsedSeconds) / 60.0)))) 分钟"
    }
}

private struct ExamRecordDetailView: View {
    let record: ExamRecord

    private var orderedStats: [(category: ExamCategory, stat: ExamCategoryStat)] {
        ExamCategory.allCases.compactMap { cat in
            guard let s = record.categoryStats[cat.rawValue], s.total > 0 else { return nil }
            return (cat, s)
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    statCell(title: "得分", value: "\(record.score)")
                    statCell(title: "答对", value: "\(record.correct)/\(record.answered)")
                    statCell(title: "总题", value: "\(record.total)")
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                InfoLine(title: "试卷", value: record.examTitle)
                InfoLine(title: "交卷时间", value: dateText)
                InfoLine(title: "用时", value: "\(record.elapsedSeconds / 60) 分 \(record.elapsedSeconds % 60) 秒")
                InfoLine(title: "作答正确率", value: "\(record.answered > 0 ? Int((record.accuracy * 100).rounded()) : 0)%")
            } header: {
                Text("成绩概览")
            }

            Section {
                if record.answers != nil, let exam = matchingExam {
                    NavigationLink {
                        ExamDetailView(
                            exam: exam,
                            mode: .exam,
                            isActive: false,
                            examRunning: .constant(false),
                            reviewRecord: record
                        )
                    } label: {
                        Label("查看评卷", systemImage: "doc.text.magnifyingglass")
                    }
                } else {
                    Text(record.answers == nil
                         ? "这次考试没有保存逐题作答，重做一次考试后即可查看完整评卷。"
                         : "找不到对应试卷，无法查看评卷。")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("评卷")
            }

            if !orderedStats.isEmpty {
                Section("各板块") {
                    ForEach(orderedStats, id: \.category) { row in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: row.category.icon)
                                    .font(.system(size: 13))
                                    .foregroundColor(.brandAccent)
                                Text(row.category.title)
                                    .font(.system(size: 15, weight: .medium))
                                Spacer(minLength: 8)
                                Text(row.stat.answered > 0 ? "\(Int((row.stat.accuracy * 100).rounded()))%" : "未作答")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.brandAccent)
                            }
                            Text("答对 \(row.stat.correct) / 作答 \(row.stat.answered) / 共 \(row.stat.total) 题")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .background(AppBackground())
        .navigationTitle("成绩详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var matchingExam: ExamIndexEntry? {
        ExamStore.shared.allExams.first { $0.examID == record.examID }
            ?? ExamStore.shared.allExams.first { exam in
                guard let key = record.examKey else { return false }
                return exam.key == key
            }
    }

    private var dateText: String {
        Self.dateFormatter.string(from: record.finishedAt)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    private func statCell(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.brandAccent)
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.card))
    }
}

private struct InfoLine: View {
    let title: String
    let value: String
    var body: some View {
        HStack {
            Text(title).font(.system(size: 14)).foregroundColor(.secondary)
            Spacer(minLength: 8)
            Text(value).font(.system(size: 14)).foregroundColor(.primary).lineLimit(1)
        }
    }
}
