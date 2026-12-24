import SwiftUI

/// 真题首页：按级别（N5–N1）列出试卷，点击进入试卷详情（听力播放 + 题目 + 解析）。
struct ExamStudyView: View {
    @AppStorage("examSelectedLevel") private var selectedLevel: String = "N1"
    @ObservedObject private var audioCache = ExamAudioCache.shared
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @State private var showWrongBook = false
    @State private var showRecords = false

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
                        VStack(spacing: 12) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 28))
                                .foregroundColor(.secondary)
                            Text("该级别暂无试卷")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(exams) { exam in
                            Button {
                                examPresenter.openOverview(exam)
                            } label: {
                                examRow(exam)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    HStack(spacing: 8) {
                        Text("\(selectedLevel) · \(exams.count) 套真题")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .textCase(nil)
                        Spacer(minLength: 8)
                        Button {
                            showRecords = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chart.bar")
                                    .font(.system(size: 13))
                                Text("成绩")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundColor(.brandAccent)
                        }
                        .buttonStyle(.plain)
                        Button {
                            showWrongBook = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "bookmark")
                                    .font(.system(size: 13))
                                Text("错题本")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundColor(.brandAccent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .background(AppBackground())
        .sheet(isPresented: $showWrongBook) {
            WrongBookView()
        }
        .sheet(isPresented: $showRecords) {
            ExamRecordsView()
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
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(exam.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.primary)
                HStack(spacing: 8) {
                    Text("JLPT \(exam.tag ?? "") · 真题")
                    if !examID.isEmpty, audioCache.hasLocal(examID) {
                        Image(systemName: "checkmark.circle")
                            .foregroundColor(.doneGreen)
                    }
                }
                .font(.system(size: 14))
                .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Color.secondary.opacity(0.5))
        }
        .contentShape(Rectangle())
    }
}
