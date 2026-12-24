import SwiftUI

/// 试卷信息页：展示真题信息与考试概览，并提供「练习 / 考试」两种做题入口。
/// 纯信息展示（不做专项跳转），视觉沿用本 App 的系统分组 + 朱红印记风格，
/// 与大号级别字 / 表格 / 胶囊按钮的第三方样式刻意区分。
struct ExamOverviewView: View {
    let exam: ExamIndexEntry
    @EnvironmentObject private var presenter: ExamDetailPresenter
    @ObservedObject private var audioCache = ExamAudioCache.shared
    @ObservedObject private var progress = ExamProgressStore.shared

    private var examDuration: TimeInterval { ExamStore.durationSeconds(tag: exam.tag) }
    private var hasAudio: Bool { ExamStore.shared.audio(for: exam) != nil }
    private var audioDownloaded: Bool { (exam.examID.map { audioCache.hasLocal($0) } ?? false) }
    private var examID: String { exam.examID ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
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
        .navigationTitle(exam.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    presenter.close()
                } label: {
                    Label("返回", systemImage: "chevron.left")
                        .font(.system(size: 15))
                }
            }
        }
    }

    /// 顶部：级别印记 + 试卷名 + 一句话概览。
    private var hero: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.brandAccent.opacity(0.55), lineWidth: 1.4)
                    .frame(width: 56, height: 56)
                Text(exam.tag ?? "JLPT")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.brandAccent)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("JLPT \(exam.tag ?? "") 真题")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.brandAccent)
                Text(exam.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.primary)
                Text("含听力 · 四个考核板块")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
    }

    /// 关键信息：时长 / 题量 / 听力音频状态，用小卡片平铺，不使用表格。
    private var infoGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("试卷信息")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.secondary)
            HStack(spacing: 10) {
                infoTile(icon: "clock", title: "考试时长", value: "\(Int(examDuration) / 60) 分钟")
                infoTile(icon: "headphones", title: "听力音频", value: hasAudio ? (audioDownloaded ? "已下载" : "按需下载") : "暂无")
            }
            let answered = progress.answeredCount(examID: examID)
            if answered > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 14))
                        .foregroundColor(.doneGreen)
                    Text("本套练习已答 \(answered) 题")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                    Spacer(minLength: 0)
                    Button("清除练习记录") { progress.reset(examID: examID) }
                        .font(.system(size: 13))
                        .foregroundColor(.brandAccent)
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
            }
        }
    }

    private func infoTile(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundColor(.brandAccent)
                Text(title)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
    }

    /// 考核板块（纯信息展示，不做专项跳转）。
    private var sectionList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("考核板块")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.secondary)
            VStack(spacing: 0) {
                ForEach(ExamCategory.allCases, id: \.self) { category in
                    HStack(spacing: 10) {
                        Image(systemName: category.icon)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.brandAccent)
                            .frame(width: 22)
                        Text(category.title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.primary)
                        Spacer(minLength: 0)
                        Text("约 \(ExamStore.sectionMinutes(tag: exam.tag, category: category)) 分钟")
                            .font(.system(size: 14))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    if category != ExamCategory.allCases.last {
                        Divider().padding(.leading, 46)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
        }
    }

    /// 两种做题模式入口。
    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("选择做题方式")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.secondary)
            modeCard(
                icon: "book.fill",
                title: "练习模式",
                subtitle: "逐题即时核对答案、查看解析与 AI 解析，答错自动收进错题本",
                mode: .practice
            )
            modeCard(
                icon: "timer",
                title: "考试模式",
                subtitle: "按真题时长倒计时，作答期间不显示答案，交卷后统一收录错题",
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
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.brandAccent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.brandAccent.opacity(0.12)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
