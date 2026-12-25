import SwiftUI

/// 关于页面：应用定位、词库与开源内容声明、学习思路致谢。
struct AboutView: View {
    private let deckURL = URL(string: "https://github.com/5mdld/anki-jlpt-decks")!
    private let kotobaURL = URL(string: "https://github.com/mistval/kotoba")!
    private let kanaAudioURL = URL(string: "https://funjapaneselearning.com")!
    private let kanjiVGURL = URL(string: "https://kanjivg.tagaini.net")!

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
                Text("五十音真人发音：FUN Japanese Learning（CC BY 4.0）")
                    .font(.system(size: 15))
                Link(destination: kanaAudioURL) {
                    Label("FUN Japanese Learning", systemImage: "arrow.up.right.square")
                        .font(.system(size: 15))
                }
                Text("假名笔顺：KanjiVG（CC BY-SA 3.0）")
                    .font(.system(size: 15))
                Link(destination: kanjiVGURL) {
                    Label("KanjiVG", systemImage: "arrow.up.right.square")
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
