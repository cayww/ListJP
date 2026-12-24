import SwiftUI

/// 真题首页：按级别（N5–N1）列出试卷，点击进入试卷详情（听力播放 + 题目 + 解析）。
struct ExamStudyView: View {
    @AppStorage("examSelectedLevel") private var selectedLevel: String = "N1"
    @ObservedObject private var audioCache = ExamAudioCache.shared
    @ObservedObject private var progress = ExamProgressStore.shared
    @State private var selectedExam: ExamIndexEntry?

    private let levels = ["N5", "N4", "N3", "N2", "N1"]

    private var exams: [ExamIndexEntry] {
        ExamStore.shared.exams(level: selectedLevel)
    }

    var body: some View {
        VStack(spacing: 0) {
            levelBar
            List {
                Section {
                    if exams.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 32))
                                .foregroundColor(.secondary)
                            Text("该级别暂无试卷")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(exams) { exam in
                            Button {
                                selectedExam = exam
                            } label: {
                                examRow(exam)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("\(selectedLevel) · \(exams.count) 套真题")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .textCase(nil)
                }
            }
            .listStyle(.insetGrouped)
        }
        .background(AppBackground())
        .sheet(item: $selectedExam) { exam in
            NavigationStack {
                ExamDetailView(exam: exam)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { selectedExam = nil }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
        }
    }

    private var levelBar: some View {
        Picker("级别", selection: $selectedLevel) {
            ForEach(levels, id: \.self) { level in
                Text(level).tag(level)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func examRow(_ exam: ExamIndexEntry) -> some View {
        let examID = exam.examID ?? ""
        let answered = progress.answeredCount(examID: examID)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(exam.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.primary)
                HStack(spacing: 6) {
                    Text("JLPT \(exam.tag ?? "") · 真题")
                    if answered > 0 {
                        Text("· 已答 \(answered) 题")
                    }
                    if !examID.isEmpty, audioCache.hasLocal(examID) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundColor(.doneGreen)
                    }
                }
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.secondary.opacity(0.5))
        }
        .contentShape(Rectangle())
    }
}
