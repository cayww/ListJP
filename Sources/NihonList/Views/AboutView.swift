import SwiftUI

/// 关于页面：应用定位、词库与开源内容声明、学习思路致谢与隐私说明。
struct AboutView: View {
    private let deckURL = URL(string: "https://github.com/5mdld/anki-jlpt-decks")!
    private let kotobaURL = URL(string: "https://github.com/mistval/kotoba")!

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NihonList")
                        .font(.system(size: 24, weight: .bold))
                    Text("JLPT N1–N5 · 单词与语法学习")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
            }

            Section("词库与音频") {
                Text("egg rolls《JLPT N1～N5 一万词》v3.5")
                    .font(.system(size: 15))
                Text("CC BY-NC 4.0 · 仅保留文本字段；真人发音为牌组附带的 NHK 播音员录音，按需下载。仅供个人学习、非商业用途。")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link(destination: deckURL) {
                    Label("GitHub 原词库", systemImage: "arrow.up.right.square")
                        .font(.system(size: 15))
                }
            }

            Section("开源内容") {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Kotoba（MIT License）")
                        .font(.system(size: 15))
                    Text("词汇精选合集来自 Kotoba 的 JLPT 阅读词表，按本地词库匹配生成。")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Link(destination: kotobaURL) {
                    Label("GitHub Kotoba", systemImage: "arrow.up.right.square")
                        .font(.system(size: 15))
                }
            }

            Section("致谢") {
                Text("学习流程与产品思路参考了 List背单词。")
                    .font(.system(size: 15))
                Text("界面、文案与代码为独立实现，与 List背单词及其他商业应用无关联。")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("数据与隐私") {
                Text("学习记录仅保存在本机，卸载后清除。")
                    .font(.system(size: 15))
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }
}
