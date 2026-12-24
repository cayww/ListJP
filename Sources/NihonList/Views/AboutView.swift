import SwiftUI

/// 关于页面：应用定位、词库与开源内容声明、学习思路致谢。
struct AboutView: View {
    private let deckURL = URL(string: "https://github.com/5mdld/anki-jlpt-decks")!
    private let kotobaURL = URL(string: "https://github.com/mistval/kotoba")!

    var body: some View {
        List {
            Section {
                Text("NihonList")
                    .font(.system(size: 24, weight: .bold))
                    .padding(.vertical, 2)
            }

            Section("词库与音频") {
                Text("egg rolls《JLPT N1～N5 一万词》v3.5")
                    .font(.system(size: 15))
                Link(destination: deckURL) {
                    Label("GitHub 原词库", systemImage: "arrow.up.right.square")
                        .font(.system(size: 15))
                }
            }

            Section("开源内容") {
                Text("Kotoba（MIT License）")
                    .font(.system(size: 15))
                Link(destination: kotobaURL) {
                    Label("GitHub Kotoba", systemImage: "arrow.up.right.square")
                        .font(.system(size: 15))
                }
            }

            Section("致谢") {
                Text("学习流程与产品思路参考了 List背单词。")
                    .font(.system(size: 15))
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }
}
