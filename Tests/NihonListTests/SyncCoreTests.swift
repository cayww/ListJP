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

    func testExamSessionRecordRoundTripsThroughSyncMerge() throws {
        let remoteID = UUID()
        let snapshot = ExamSessionSnapshot(
            answers: ["q1": 2],
            remainingSeconds: 1500,
            currentQuestionID: "q2",
            scrollRowID: "q-q2",
            expandedCategories: ["grammar", "reading"]
        )
        let revision = SyncRevision(counter: 5, deviceID: remoteID)
        var map = SyncedMap<ExamSessionSnapshot>()
        map.entries["exam-1"] = SyncedEntry(value: snapshot, revision: revision)
        let record = SyncRecord(revision: revision, deviceName: "Remote", payload: map)
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(SyncRecord<SyncedMap<ExamSessionSnapshot>>.self, from: data)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: UUID(), deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessions,
            localItems: [:],
            known: [:],
            records: [decoded],
            clock: clock
        )

        XCTAssertEqual(result.items["exam-1"], snapshot)
        XCTAssertTrue(result.needsPublish)
        XCTAssertEqual(result.payload.entries["exam-1"]?.value, Optional(snapshot))
    }
}