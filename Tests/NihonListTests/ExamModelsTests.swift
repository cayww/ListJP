import Foundation
import XCTest
@testable import NihonList

final class ExamModelsTests: XCTestCase {
    func testExamPlainTextCleansRubyFallbackAndControlCharacters() {
        XCTAssertEqual(
            examPlainText("<ruby>漢字<rp>(</rp><rt>かんじ</rt><rp>)</rp></ruby>"),
            "漢字かんじ"
        )
        XCTAssertEqual(examPlainText("A\u{0001}B"), "A B")
        XCTAssertEqual(examPlainText("A\u{200B}B"), "AB")
        XCTAssertEqual(examPlainText("&#9315;&#x25CF;"), "④●")
    }

    func testExamAttributedTextPreservesUnderlinedSpaces() {
        let attributed = examAttributedText("<u>漢&nbsp;&nbsp;字</u>")
        XCTAssertEqual(attributed.characters.map { String($0) }.joined(), "漢  字")
    }

    func testExamSingleLineMergesBreaks() {
        XCTAssertEqual(examSingleLine("あ<br>い"), "あ い")
    }

    func testBackupArchiveRoundTripAndRequiredExamSessions() throws {
        let snapshot = ExamSessionSnapshot(
            answers: ["q1": 2],
            remainingSeconds: 1200,
            currentQuestionID: "q1",
            scrollRowID: "q-q1",
            expandedCategories: ["grammar"]
        )
        let archive = BackupArchive(
            state: PersistedState(),
            examAnswers: ["exam": ["q1": 1]],
            examSessions: ["exam": snapshot]
        )
        let data = try JSONEncoder().encode(archive)
        let decoded = try JSONDecoder().decode(BackupArchive.self, from: data)
        XCTAssertEqual(decoded.examSessions["exam"], Optional(snapshot))
        XCTAssertEqual(decoded.examAnswers["exam"]?["q1"] ?? -1, 1)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "examSessions")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(BackupArchive.self, from: legacyData))
    }
}
