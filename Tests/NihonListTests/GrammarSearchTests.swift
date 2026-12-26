import Foundation
import XCTest
@testable import NihonList

final class GrammarSearchTests: XCTestCase {
    private func makePoint(meaning: String = "表示某种含义", attention: String = "") -> GrammarPoint {
        GrammarPoint(
            id: "test",
            pattern: "〜テスト",
            level: "N3",
            kana: "てすと",
            category: "文法",
            meaning: meaning,
            basis: "",
            similar: [],
            senses: [
                GrammarSense(
                    meaning: "测试含义",
                    jpMeaning: "",
                    connection: "名词＋テスト",
                    category: "文法",
                    explainCN: "测试说明",
                    explainJP: "",
                    attentionCN: attention,
                    attentionJP: "",
                    examples: []
                )
            ],
            comparisons: []
        )
    }

    func testGrammarFieldsIncludeAttentionText() {
        let point = makePoint(attention: "注意：前项不能是过去时。")
        let fields = StudySearchEngine.grammarFields(point)

        XCTAssertTrue(fields.contains("注意：前项不能是过去时。"))
        XCTAssertTrue(fields.contains("测试说明"))
        XCTAssertTrue(fields.contains("名词＋テスト"))
    }

    func testGrammarSearchTextIncludesAttentionText() {
        let point = makePoint(attention: "只用于否定句。")
        let normalized = point.searchText

        XCTAssertTrue(normalized.contains(SearchTextNormalizer.normalize("只用于否定句。")))
        XCTAssertTrue(normalized.contains(SearchTextNormalizer.normalize("测试说明")))
    }
}