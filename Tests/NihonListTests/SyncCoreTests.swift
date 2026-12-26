import Foundation
import XCTest
@testable import NihonList

final class SyncCoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SyncCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
    }

    func testHasRemoteDeviceEntriesIgnoresOwnDirectoryAndDSStore() {
        let ownID = UUID()
        let remoteID = UUID()
        let own = SyncFileStore.devicesDirectory(in: directory).appendingPathComponent(ownID.uuidString)
        let remote = SyncFileStore.devicesDirectory(in: directory).appendingPathComponent(remoteID.uuidString)
        let dsStore = SyncFileStore.devicesDirectory(in: directory).appendingPathComponent(".DS_Store")

        XCTAssertFalse(SyncFileStore.hasRemoteDeviceEntries([own, dsStore], excludingDeviceID: ownID))
        XCTAssertTrue(SyncFileStore.hasRemoteDeviceEntries([own, dsStore, remote], excludingDeviceID: ownID))
    }

    func testReadAllDomainFilesSingleDeviceReturnsLocalDataWithoutQuietRoundDelay() async throws {
        let ownID = UUID()
        let payload = Data("{\"ok\":true}".utf8)
        try SyncFileStore.writeDomainData(payload, domain: .preferences, in: directory, deviceID: ownID)

        let startedAt = Date()
        let result = try await SyncFileStore.readAllDomainFiles(in: directory, excludingDeviceID: ownID)
        let elapsed = Date().timeIntervalSince(startedAt)

        XCTAssertEqual(result.files[.preferences], [payload])
        XCTAssertFalse(result.hasPendingDownloads)
        // 旧实现即使只有本机设备目录也要走 3 轮 quiet-round（约 0.75s），这里守住单设备快速返回。
        XCTAssertLessThan(elapsed, 0.6, "单设备且无远端目录时不应等待多轮 quiet-round")
    }

    func testExamSessionMetaRecordRoundTripsThroughSyncMerge() throws {
        let remoteID = UUID()
        let meta = ExamSessionMeta(
            remainingSeconds: 1500,
            currentQuestionID: "q2",
            scrollRowID: "q-q2",
            expandedCategories: ["grammar", "reading"]
        )
        let revision = SyncRevision(counter: 5, deviceID: remoteID)
        var map = SyncedMap<ExamSessionMeta>()
        map.entries["exam-1"] = SyncedEntry(value: meta, revision: revision)
        let record = SyncRecord(revision: revision, deviceName: "Remote", payload: map)
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(SyncRecord<SyncedMap<ExamSessionMeta>>.self, from: data)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: UUID(), deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessions,
            localItems: [:],
            known: [:],
            records: [decoded],
            clock: clock
        )

        XCTAssertEqual(result.items["exam-1"], meta)
        XCTAssertTrue(result.needsPublish)
        let entry = try XCTUnwrap(result.payload.entries["exam-1"])
        XCTAssertEqual(entry.value, meta)
    }

    func testExamSessionAnswersMergePerQuestionAcrossDevices() throws {
        let remoteID = UUID()
        let localItem = SyncedExamAnswer(examID: "exam-1", questionID: "q1", option: 1)
        let remoteItem = SyncedExamAnswer(examID: "exam-1", questionID: "q2", option: 3)
        let revision = SyncRevision(counter: 5, deviceID: remoteID)
        var map = SyncedMap<SyncedExamAnswer>()
        map.entries[remoteItem.key] = SyncedEntry(value: remoteItem, revision: revision)
        let record = SyncRecord(revision: revision, deviceName: "Remote", payload: map)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: UUID(), deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessionAnswers,
            localItems: [localItem.key: localItem],
            known: [:],
            records: [record],
            clock: clock
        )

        XCTAssertEqual(result.items.count, 2)
        XCTAssertEqual(result.items[localItem.key], localItem)
        XCTAssertEqual(result.items[remoteItem.key], remoteItem)
    }

    func testExamSessionAnswerConflictUsesNewerRemoteRevision() throws {
        let localID = UUID()
        let remoteID = UUID()
        let localItem = SyncedExamAnswer(examID: "exam-1", questionID: "q1", option: 1)
        let remoteItem = SyncedExamAnswer(examID: "exam-1", questionID: "q1", option: 2)
        let oldRevision = SyncRevision(counter: 1, deviceID: localID)
        let remoteRevision = SyncRevision(counter: 5, deviceID: remoteID)
        let known = [
            localItem.key: KnownEntry(digest: SyncDigest.hash(localItem), revision: oldRevision)
        ]
        var map = SyncedMap<SyncedExamAnswer>()
        map.entries[remoteItem.key] = SyncedEntry(value: remoteItem, revision: remoteRevision)
        let record = SyncRecord(revision: remoteRevision, deviceName: "Remote", payload: map)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: UUID(), deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessionAnswers,
            localItems: [localItem.key: localItem],
            known: known,
            records: [record],
            clock: clock
        )

        XCTAssertEqual(result.items[localItem.key], remoteItem)
        XCTAssertFalse(result.localEdits)
        XCTAssertTrue(result.needsPublish)
    }

    func testExamSessionMetaLocalEditPublishesNewerRevision() throws {
        let localID = UUID()
        let oldMeta = ExamSessionMeta(remainingSeconds: 1200)
        let newMeta = ExamSessionMeta(remainingSeconds: 900, currentQuestionID: "q3")
        let oldRevision = SyncRevision(counter: 1, deviceID: localID)
        let known = [
            "exam-1": KnownEntry(digest: SyncDigest.hash(oldMeta), revision: oldRevision)
        ]
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")
        clock.observe(oldRevision)

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessions,
            localItems: ["exam-1": newMeta],
            known: known,
            records: [],
            clock: clock
        )

        XCTAssertTrue(result.localEdits)
        XCTAssertTrue(result.needsPublish)
        XCTAssertEqual(result.items["exam-1"], newMeta)
        let entry = try XCTUnwrap(result.payload.entries["exam-1"])
        XCTAssertEqual(entry.value, newMeta)
        let knownEntry = try XCTUnwrap(result.known["exam-1"])
        XCTAssertEqual(knownEntry.digest, SyncDigest.hash(newMeta))
        XCTAssertGreaterThan(knownEntry.revision.counter, oldRevision.counter)
    }

    func testExamSessionMetaDeletionPublishesTombstone() throws {
        let localID = UUID()
        let oldMeta = ExamSessionMeta(remainingSeconds: 1200)
        let oldRevision = SyncRevision(counter: 1, deviceID: localID)
        let known = [
            "exam-1": KnownEntry(digest: SyncDigest.hash(oldMeta), revision: oldRevision)
        ]
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")
        clock.observe(oldRevision)

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessions,
            localItems: [:],
            known: known,
            records: [],
            clock: clock
        )

        XCTAssertNil(result.items["exam-1"])
        XCTAssertTrue(result.localEdits)
        XCTAssertTrue(result.needsPublish)
        let tombstone = try XCTUnwrap(result.payload.entries["exam-1"])
        XCTAssertNil(tombstone.value)
        XCTAssertNil(result.known["exam-1"]?.digest)
        XCTAssertNotNil(result.known["exam-1"]?.deletedAt)
    }
}
