import Foundation
import XCTest
@testable import NihonList

final class ExamSessionStoreTests: XCTestCase {
    private var directory: URL!
    private var fileURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExamSessionStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("exam-sessions.json")
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
        fileURL = nil
        try super.tearDownWithError()
    }

    private func snapshot(answer: Int = 1, remaining: Int = 1200) -> ExamSessionSnapshot {
        ExamSessionSnapshot(
            answers: ["q1": answer],
            remainingSeconds: remaining,
            currentQuestionID: "q1",
            scrollRowID: "q-q1",
            expandedCategories: ["grammar"]
        )
    }

    private func readDiskSessions() throws -> [String: ExamSessionSnapshot] {
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([String: ExamSessionSnapshot].self, from: data)
    }

    @MainActor
    func testSaveFlushWritesSnapshotAndReloadsFromDisk() throws {
        let store = ExamSessionStore(fileURL: fileURL)
        let value = snapshot(answer: 2, remaining: 900)
        store.save(examID: "exam-1", snapshot: value)
        XCTAssertEqual(store.session(for: "exam-1"), value)

        store.flushSynchronously()
        XCTAssertEqual(try readDiskSessions()["exam-1"], value)

        let reloaded = ExamSessionStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.session(for: "exam-1"), value)
    }

    @MainActor
    func testRapidSavesAreSerializedAndFlushWaitsForLatestSnapshot() throws {
        let store = ExamSessionStore(fileURL: fileURL)
        for answer in 1...25 {
            store.save(examID: "exam-1", snapshot: snapshot(answer: answer))
        }
        store.flushSynchronously()

        XCTAssertEqual(store.session(for: "exam-1")?.answers["q1"], 25)
        XCTAssertEqual(try readDiskSessions()["exam-1"]?.answers["q1"], 25)
    }

    @MainActor
    func testSaveIgnoresEmptyExamIDAndUnchangedSnapshot() throws {
        let store = ExamSessionStore(fileURL: fileURL)
        store.save(examID: "", snapshot: snapshot())
        XCTAssertTrue(store.sessions.isEmpty)

        let value = snapshot()
        store.save(examID: "exam-1", snapshot: value)
        store.save(examID: "exam-1", snapshot: value)
        store.flushSynchronously()

        let disk = try readDiskSessions()
        XCTAssertEqual(disk.count, 1)
        XCTAssertEqual(disk["exam-1"], value)
    }

    @MainActor
    func testRemovePersistsDeletionAndReloads() throws {
        let store = ExamSessionStore(fileURL: fileURL)
        store.save(examID: "exam-1", snapshot: snapshot())
        store.save(examID: "exam-2", snapshot: snapshot(answer: 2))
        store.flushSynchronously()

        store.remove(examID: "exam-1")
        store.flushSynchronously()
        XCTAssertNil(store.session(for: "exam-1"))
        XCTAssertNotNil(store.session(for: "exam-2"))
        XCTAssertNil(try readDiskSessions()["exam-1"])

        store.remove(examID: "exam-2")
        store.flushSynchronously()
        XCTAssertTrue(try readDiskSessions().isEmpty)
        XCTAssertTrue(ExamSessionStore(fileURL: fileURL).sessions.isEmpty)
    }

    @MainActor
    func testRemoveAllClearsSessionsAdvancesGenerationAndPersists() throws {
        let store = ExamSessionStore(fileURL: fileURL)
        store.save(examID: "exam-1", snapshot: snapshot())
        store.flushSynchronously()
        let previousGeneration = store.generation

        store.removeAll()
        XCTAssertTrue(store.sessions.isEmpty)
        XCTAssertNotEqual(store.generation, previousGeneration)

        store.flushSynchronously()
        XCTAssertTrue(try readDiskSessions().isEmpty)
    }

    @MainActor
    func testReplaceAllReplacesSessionsAdvancesGenerationAndPersists() throws {
        let store = ExamSessionStore(fileURL: fileURL)
        store.save(examID: "old", snapshot: snapshot(answer: 1))
        store.flushSynchronously()
        let previousGeneration = store.generation
        let replacement = ["new": snapshot(answer: 3, remaining: 600)]

        store.replaceAll(replacement)
        XCTAssertEqual(store.sessions, replacement)
        XCTAssertNotEqual(store.generation, previousGeneration)

        store.flushSynchronously()
        XCTAssertEqual(try readDiskSessions(), replacement)
        XCTAssertEqual(ExamSessionStore(fileURL: fileURL).sessions, replacement)
    }

    @MainActor
    func testInitializationWithCorruptFileStartsEmptyAndRecoversAfterSave() throws {
        try Data("not-json".utf8).write(to: fileURL)
        let store = ExamSessionStore(fileURL: fileURL)
        XCTAssertTrue(store.sessions.isEmpty)

        let value = snapshot(answer: 4)
        store.save(examID: "exam-1", snapshot: value)
        store.flushSynchronously()

        XCTAssertEqual(try readDiskSessions()["exam-1"], value)
    }

    @MainActor
    func testApplySyncedSessionsPreservesGenerationAndPersists() throws {
        let store = ExamSessionStore(fileURL: fileURL)
        store.save(examID: "exam-1", snapshot: snapshot())
        store.flushSynchronously()
        let generation = store.generation

        let replacement = ["exam-2": snapshot(answer: 2, remaining: 600)]
        store.applySynced(replacement)

        XCTAssertEqual(store.sessions, replacement)
        XCTAssertEqual(store.generation, generation)
        XCTAssertNotNil(store.externalExamRevisions["exam-1"])
        XCTAssertNotNil(store.externalExamRevisions["exam-2"])
        store.flushSynchronously()
        XCTAssertEqual(try readDiskSessions(), replacement)
    }

    @MainActor
    func testApplySyncedMarksOnlyChangedExams() throws {
        let store = ExamSessionStore(fileURL: fileURL)
        store.save(examID: "exam-1", snapshot: snapshot(answer: 1))
        store.save(examID: "exam-2", snapshot: snapshot(answer: 2))
        XCTAssertNil(store.externalExamRevisions["exam-1"])

        var replacement = store.sessions
        replacement["exam-2"] = snapshot(answer: 3)
        store.applySynced(replacement)

        XCTAssertNil(store.externalExamRevisions["exam-1"])
        XCTAssertNotNil(store.externalExamRevisions["exam-2"])
        XCTAssertEqual(store.sessions["exam-2"]?.answers["q1"], 3)
    }

    @MainActor
    func testApplySyncedWithSameSessionsDoesNotMarkExternalChange() throws {
        let store = ExamSessionStore(fileURL: fileURL)
        store.save(examID: "exam-1", snapshot: snapshot())
        let before = store.sessions
        store.applySynced(before)

        XCTAssertEqual(store.sessions, before)
        XCTAssertTrue(store.externalExamRevisions.isEmpty)
    }
}