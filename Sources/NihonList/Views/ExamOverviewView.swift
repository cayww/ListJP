import Foundation
import SwiftUI

/// 试卷信息页：展示真题信息与考试概览，并提供「练习 / 考试」两种做题入口。
/// 视觉沿用本 App 的系统分组与朱印「済」记号，不使用第三方考试页的大号级别字、表格或胶囊按钮。
struct ExamOverviewView: View {
    let exam: ExamIndexEntry
    @EnvironmentObject private var presenter: ExamDetailPresenter
    @ObservedObject private var progress = ExamProgressStore.shared
    @ObservedObject private var sessionStore = ExamSessionStore.shared
    @State private var showClearRecordConfirm = false

    private var examDuration: TimeInterval { ExamStore.durationSeconds(tag: exam.tag) }
    private var hasAudio: Bool { ExamStore.shared.audio(for: exam) != nil }
    private var examID: String { exam.examID ?? "" }
    private var pausedSession: ExamSessionSnapshot? { sessionStore.session(for: examID) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                infoGrid
                sectionList
                modeSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .alert("清除本套答题记录？", isPresented: $showClearRecordConfirm) {
            Button("清除", role: .destructive) { progress.reset(examID: examID) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清空本套试卷的作答进度，不影响其他试卷、错题本与收藏本。")
        }
    }

    /// 顶部：朱印级别标记 + 试卷名称。朱印是贯穿全 App 的唯一记号。
    private var hero: some View {
        HStack(alignment: .center, spacing: 16) {
            Text(exam.tag ?? "JLPT")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.brandAccent)
                .frame(width: 52, height: 52)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.brandAccent.opacity(0.55), lineWidth: 1.4)
                )
            VStack(alignment: .leading, spacing: 4) {
                Text(exam.title)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.primary)
                Text("JLPT \(exam.tag ?? "") 真题")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    /// 关键信息：时长、听力音频状态，以及本套练习的已答进度。
    private var infoGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("试卷信息")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                infoTile(title: "考试时长") { Text("\(Int(examDuration) / 60) 分钟") }
                infoTile(title: "听力音频") {
                    ExamAudioAvailabilityText(examID: examID, hasAudio: hasAudio)
                }
            }
            let answered = progress.answeredCount(examID: examID)
            if answered > 0 {
                HStack(spacing: 8) {
                    Text("本套练习已答 \(answered) 题")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                    Spacer(minLength: 0)
                    Button("清除记录") { showClearRecordConfirm = true }
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
            }
            if let session = pausedSession {
                pausedExamBanner(session)
            }
        }
    }

    /// 暂停中的考试提示：说明这套试卷存在可恢复的考试进度。
    private func pausedExamBanner(_ session: ExamSessionSnapshot) -> some View {
        let remaining = max(0, session.remainingSeconds)
        let remainingText = String(format: "%d:%02d", remaining / 60, remaining % 60)
        return HStack(spacing: 10) {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.brandAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text("考试暂停中")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.primary)
                Text("已答 \(session.answers.count) 题 · 剩余 \(remainingText)")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.brandAccent.opacity(0.10))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("考试暂停中，已答 \(session.answers.count) 题，剩余 \(remainingText)")
    }

    private func infoTile<Content: View>(title: String, @ViewBuilder value: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
            value()
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
    }

    /// 考核板块与参考用时（纯信息展示，不做专项跳转）。
    private var sectionList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("考核板块")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
            VStack(spacing: 0) {
                ForEach(ExamCategory.allCases, id: \.self) { category in
                    HStack(spacing: 12) {
                        Image(systemName: category.icon)
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                            .frame(width: 20)
                        Text(category.title)
                            .font(.system(size: 15))
                            .foregroundColor(.primary)
                        Spacer(minLength: 0)
                        Text("约 \(ExamStore.sectionMinutes(tag: exam.tag, category: category)) 分钟")
                            .font(.system(size: 14))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    if category != ExamCategory.allCases.last {
                        Divider().padding(.leading, 48)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
        }
    }

    /// 两种做题模式入口。
    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("选择做题方式")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
            modeCard(
                icon: "book",
                title: "练习模式",
                subtitle: "逐题查看答案与解析，错题可手动加入错题本",
                mode: .practice
            )
            modeCard(
                icon: pausedSession == nil ? "timer" : "pause.circle",
                title: "考试模式",
                subtitle: pausedSession.map { "继续上次暂停的考试（已答 \($0.answers.count) 题）" }
                    ?? "倒计时作答，交卷后查看成绩与解析",
                mode: .exam
            )
        }
    }

    private func modeCard(icon: String, title: String, subtitle: String, mode: ExamMode) -> some View {
        Button {
            presenter.start(exam, mode: mode)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
