import SwiftUI

/// 五十音图：平假名 / 片假名切换，点按任意假名朗读，附带浊音 / 半浊音 / 拗音。
struct KanaTableView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var script: KanaScript = .hiragana
    @State private var activeKana: String? = nil

    private enum KanaScript: String, CaseIterable, Identifiable {
        case hiragana
        case katakana
        var id: String { rawValue }
        var title: String { self == .hiragana ? "平假名" : "片假名" }
    }

    private struct Cell: Identifiable {
        let id: String
        let row: String
        let col: Int
        let base: String   // 清音
        let voiced: String?   // 浊音
        let semiVoiced: String?  // 半浊音
    }

    private let rows = ["あ", "か", "さ", "た", "な", "は", "ま", "や", "ら", "わ"]
    private let cols = ["あ", "い", "う", "え", "お"]

    private func cell(row: String, col: Int) -> Cell {
        let map: [String: [String]] = [
            "あ": ["あ", "い", "う", "え", "お"],
            "か": ["か", "き", "く", "け", "こ"],
            "さ": ["さ", "し", "す", "せ", "そ"],
            "た": ["た", "ち", "つ", "て", "と"],
            "な": ["な", "に", "ぬ", "ね", "の"],
            "は": ["は", "ひ", "ふ", "へ", "ほ"],
            "ま": ["ま", "み", "む", "め", "も"],
            "や": ["や", "", "ゆ", "", "よ"],
            "ら": ["ら", "り", "る", "れ", "ろ"],
            "わ": ["わ", "", "", "", "を"],
        ]
        let voicedMap: [String: [String]] = [
            "か": ["が", "ぎ", "ぐ", "げ", "ご"],
            "さ": ["ざ", "じ", "ず", "ぜ", "ぞ"],
            "た": ["だ", "ぢ", "づ", "で", "ど"],
            "は": ["ば", "び", "ぶ", "べ", "ぼ"],
        ]
        let semiMap: [String: [String]] = ["は": ["ぱ", "ぴ", "ぷ", "ぺ", "ぽ"]]
        let base = map[row]?[col] ?? ""
        let voiced = voicedMap[row]?[col]
        let semi = semiMap[row]?[col]
        return Cell(
            id: "\(row)\(col)",
            row: row,
            col: col,
            base: base,
            voiced: voiced,
            semiVoiced: semi
        )
    }

    private let youon: [String] = ["きゃ", "きゅ", "きょ", "しゃ", "しゅ", "しょ", "ちゃ", "ちゅ", "ちょ",
                                   "にゃ", "にゅ", "にょ", "ひゃ", "ひゅ", "ひょ", "みゃ", "みゅ", "みょ",
                                   "りゃ", "りゅ", "りょ", "ぎゃ", "ぎゅ", "ぎょ", "じゃ", "じゅ", "じょ",
                                   "びゃ", "びゅ", "びょ", "ぴゃ", "ぴゅ", "ぴょ"]

    private func kana(_ hira: String) -> String {
        guard script == .katakana else { return hira }
        var out = ""
        let chars = Array(hira)
        var i = 0
        let small: [String: String] = [
            "ゃ": "ャ", "ゅ": "ュ", "ょ": "ョ", "っ": "ッ",
        ]
        let main: [String: String] = [
            "あ": "ア", "い": "イ", "う": "ウ", "え": "エ", "お": "オ",
            "か": "カ", "き": "キ", "く": "ク", "け": "ケ", "こ": "コ",
            "さ": "サ", "し": "シ", "す": "ス", "せ": "セ", "そ": "ソ",
            "た": "タ", "ち": "チ", "つ": "ツ", "て": "テ", "と": "ト",
            "な": "ナ", "に": "ニ", "ぬ": "ヌ", "ね": "ネ", "の": "ノ",
            "は": "ハ", "ひ": "ヒ", "ふ": "フ", "へ": "ヘ", "ほ": "ホ",
            "ま": "マ", "み": "ミ", "む": "ム", "め": "メ", "も": "モ",
            "や": "ヤ", "ゆ": "ユ", "よ": "ヨ",
            "ら": "ラ", "り": "リ", "る": "ル", "れ": "レ", "ろ": "ロ",
            "わ": "ワ", "を": "ヲ", "ん": "ン",
            "が": "ガ", "ぎ": "ギ", "ぐ": "グ", "げ": "ゲ", "ご": "ゴ",
            "ざ": "ザ", "じ": "ジ", "ず": "ズ", "ぜ": "ゼ", "ぞ": "ゾ",
            "だ": "ダ", "ぢ": "ヂ", "づ": "ヅ", "で": "デ", "ど": "ド",
            "ば": "バ", "び": "ビ", "ぶ": "ブ", "べ": "ベ", "ぼ": "ボ",
            "ぱ": "パ", "ぴ": "ピ", "ぷ": "プ", "ぺ": "ペ", "ぽ": "ポ",
        ]
        while i < chars.count {
            let c = String(chars[i])
            if i + 1 < chars.count, let s = small[String(chars[i + 1])], let m = main[c] {
                out += m + s
                i += 2
            } else {
                out += main[c] ?? c
                i += 1
            }
        }
        return out
    }

    private func speak(_ text: String) {
        guard !text.isEmpty else { return }
        activeKana = text
        SpeechService.shared.speak(text, language: "ja-JP", rate: Float(store.settings.speechRate))
        ToolHaptic.tap()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("假名", selection: $script) {
                        ForEach(KanaScript.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Text("点按任意假名朗读")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)

                    // 清音表
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("清音")
                        HStack(spacing: 4) {
                            kanaCell("")
                                .frame(width: 28)
                            ForEach(cols, id: \.self) { col in
                                kanaCell(kana(col))
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        ForEach(rows, id: \.self) { row in
                            HStack(spacing: 4) {
                                kanaCell(kana(row))
                                    .frame(width: 28)
                                ForEach(0..<cols.count, id: \.self) { col in
                                    kanaCell(kana(cell(row: row, col: col).base))
                                        .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        HStack(spacing: 4) {
                            kanaCell(kana("ん"))
                                .frame(width: 28)
                            ForEach(0..<cols.count, id: \.self) { _ in
                                kanaCell("")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }

                    // 浊音 / 半浊音
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("浊音 · 半浊音")
                        ForEach(["か", "さ", "た", "は"], id: \.self) { row in
                            HStack(spacing: 4) {
                                Spacer().frame(width: 28)
                                ForEach(0..<cols.count, id: \.self) { col in
                                    let c = cell(row: row, col: col)
                                    if let v = c.voiced, let s = c.semiVoiced {
                                        VStack(spacing: 2) {
                                            kanaCell(kana(v))
                                            kanaCell(kana(s))
                                        }
                                        .frame(maxWidth: .infinity)
                                    } else {
                                        kanaCell(c.voiced.map { kana($0) } ?? "")
                                            .frame(maxWidth: .infinity)
                                    }
                                }
                            }
                        }
                    }

                    // 拗音
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("拗音")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 6)], spacing: 6) {
                            ForEach(youon, id: \.self) { y in
                                kanaCell(kana(y))
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("五十音表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onDisappear { SpeechService.shared.stop() }
        }
        .presentationDragIndicator(.visible)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.primary)
    }

    private func kanaCell(_ text: String) -> some View {
        Group {
            if text.isEmpty {
                Color.clear.frame(height: 40)
            } else {
                Button {
                    speak(text)
                } label: {
                    Text(text)
                        .font(.system(size: 20))
                        .foregroundColor(activeKana == text ? .white : .primary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(activeKana == text ? Color.brandAccent : Color.card)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
