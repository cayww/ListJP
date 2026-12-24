import SwiftUI

/// 真题与听力设置：展示资源与缓存占用，支持清除已下载听力、试卷缓存与答题记录。
struct ExamSettingsView: View {
    @ObservedObject private var audioCache = ExamAudioCache.shared
    @ObservedObject private var progress = ExamProgressStore.shared
    @State private var paperBytes: Int64 = ExamPaperLoader.cachedBytes()

    var body: some View {
        Form {
            Section("资源") {
                SettingsInfoRow(title: "试卷", value: "\(ExamStore.shared.allExams.count) 套")
                SettingsInfoRow(title: "听力音频", value: "\(ExamStore.shared.audioIndex.count) 个")
                SettingsInfoRow(title: "已下载听力", value: byteText(audioCache.cachedBytes))
                SettingsInfoRow(title: "已缓存试卷", value: byteText(paperBytes))
                SettingsInfoRow(title: "已答题目", value: "\(progress.totalAnswered) 题")
            }
            Section("清除") {
                Button("清除已下载的听力音频", role: .destructive) {
                    audioCache.clearAll()
                }
                .disabled(audioCache.cachedBytes == 0)
                Button("清除已缓存试卷", role: .destructive) {
                    ExamPaperLoader.clearCache()
                    paperBytes = ExamPaperLoader.cachedBytes()
                }
                .disabled(paperBytes == 0)
                Button("清除答题记录", role: .destructive) {
                    progress.resetAll()
                }
                .disabled(progress.totalAnswered == 0)
            }
            Section {
                Text("真题听力与试卷首次使用时从 Gitee 按需下载，下载后可离线使用；答题记录仅保存在本机。")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("真题与听力")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            paperBytes = ExamPaperLoader.cachedBytes()
        }
    }

    private func byteText(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 MB" }
        let mb = Double(bytes) / 1_048_576
        if mb >= 1024 {
            return String(format: "%.1f GB", mb / 1024)
        }
        return String(format: "%.1f MB", mb)
    }
}
