import XCTest
@testable import SquatCore

final class WorkoutDeliveryTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var identity: Ownership.Change { .init(start: start, owner: "A") }

    private func record(id: UUID = UUID(), after seconds: Double = 0, count: Int = 10) -> Workout {
        Workout(id: id, startedAt: start.addingTimeInterval(seconds), duration: 30,
                count: count, detected: 9, confidence: 0.9)
    }

    private func makeFile() -> WorkoutArchiveFile {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return WorkoutArchiveFile(url: folder.appending(path: "workouts.json"))
    }

    func testWatchRetainsPendingUntilReceiptIsDurable() throws {
        let watch = makeFile()
        let workout = record()
        func write(_ next: WorkoutArchive) -> Bool { (try? watch.write(next)) != nil }
        let empty = try watch.read()
        XCTAssertEqual(empty.saveForDelivery(workout, identity: identity) { _ in false }, .failed)
        XCTAssertTrue(try watch.read().workouts.isEmpty)
        XCTAssertEqual(empty.saveForDelivery(workout, identity: identity, commit: write), .inserted)
        let pending = try watch.read()
        XCTAssertEqual(pending.workouts, [workout])
        XCTAssertEqual(pending.identities?[workout.id], identity)
        XCTAssertFalse(pending.acknowledge(workout.id) { _ in false })
        XCTAssertEqual(try watch.read().pending, [workout.id])
        XCTAssertTrue(pending.acknowledge(workout.id, commit: write))
        let done = try watch.read()
        XCTAssertTrue(done.pending.isEmpty)
        XCTAssertEqual(done.workouts, [workout])
        func unexpectedWrite(_ next: WorkoutArchive) -> Bool { XCTFail("Must not rewrite the archive"); return false }
        XCTAssertTrue(done.acknowledge(workout.id, commit: unexpectedWrite))
        XCTAssertEqual(done.saveForDelivery(workout, identity: identity, commit: unexpectedWrite), .duplicate)
        XCTAssertEqual(done.saveForDelivery(record(id: workout.id, count: 11), identity: identity, commit: unexpectedWrite), .failed)
        XCTAssertEqual(done.saveForDelivery(workout, identity: .init(start: start, owner: "B"), commit: unexpectedWrite), .failed)
    }

    func testUnreadableArchiveIsNotAFirstLaunch() throws {
        let file = makeFile()
        try file.write(WorkoutArchive(workouts: [record()]))
        let partial = Data(#"{"workouts":["#.utf8)
        try partial.write(to: file.url)
        XCTAssertThrowsError(try file.read())
        XCTAssertEqual(try Data(contentsOf: file.url), partial)
        XCTAssertThrowsError(try WorkoutArchiveFile(url: file.url.appending(path: "blocked")).write(WorkoutArchive()))
    }

    func testPhoneRestartAfterCommitBeforeReceiptOnlyResendsReceipt() throws {
        let watch = makeFile(), phone = makeFile()
        var accounts = AccountArchive()
        accounts.ownership.select("A", at: start)
        try phone.write(WorkoutArchive(accounts: accounts))
        for workout in [record(), record(after: 120)] {
            XCTAssertEqual(try watch.read().saveForDelivery(workout, identity: identity) {
                (try? watch.write($0)) != nil
            }, .inserted)
        }

        var writes = 0, backupRequests = 0
        for attempt in 1...2 {
            let restored = try watch.read()
            XCTAssertEqual(restored.pending.count, 2)
            for workout in restored.workouts where restored.pending.contains(workout.id) {
                let packet = try WorkoutDelivery(workout, identity: restored.identities?[workout.id]).packet()
                let delivery = try XCTUnwrap(WorkoutDelivery(packet: packet))
                XCTAssertEqual(delivery.identity, identity)
                let current = try XCTUnwrap(phone.read().accounts)
                let result = delivery.deliver(to: current) { next in
                    writes += 1
                    return (try? phone.write(WorkoutArchive(accounts: next))) != nil
                }
                XCTAssertTrue(result.shouldAcknowledge)
                if result.shouldStartBackup(for: "A") { backupRequests += 1 }
                if attempt == 1 { continue } // Process exits before the receipt or network request.
                XCTAssertEqual(result, .duplicate)
                XCTAssertTrue(try watch.read().acknowledge(workout.id) { (try? watch.write($0)) != nil })
            }
        }
        XCTAssertEqual(writes, 2)
        XCTAssertEqual(backupRequests, 2)
        XCTAssertTrue(try watch.read().pending.isEmpty)
        let profile = try XCTUnwrap(phone.read().accounts?.active)
        XCTAssertEqual(profile.pendingBackupCount, 2)
        XCTAssertEqual(profile.workouts, try watch.read().workouts)
        XCTAssertEqual(profile.workouts.count, 2)
        let progress = DailyProgress(goal: profile.dailyGoal, saved: profile.workouts.reduce(0) { $0 + $1.count })
        XCTAssertEqual(progress.total, 20)
        XCTAssertEqual(progress.completedSets, 1)
    }

    func testOnlyDurableNewActiveRecordsTriggerBackup() throws {
        var accounts = AccountArchive()
        accounts.ownership.select("A", at: start)
        let workout = record()
        let delivery = WorkoutDelivery(workout, identity: identity)
        let failed = delivery.deliver(to: accounts) { _ in false }
        XCTAssertEqual(failed, .writeFailed)
        XCTAssertFalse(failed.shouldAcknowledge)
        XCTAssertFalse(failed.shouldStartBackup(for: "A"))
        accounts.ownership.select("B", at: start.addingTimeInterval(60))
        let late = delivery.deliver(to: accounts) { accounts = $0; return true }
        XCTAssertTrue(late.shouldAcknowledge)
        XCTAssertFalse(late.shouldStartBackup(for: "B"))
        let offline = WorkoutDelivery(record(after: 120), identity: identity)
        let review = offline.deliver(to: accounts) { accounts = $0; return true }
        XCTAssertTrue(review.shouldAcknowledge)
        XCTAssertFalse(review.shouldStartBackup(for: "A"))
        func noWrite(_ next: AccountArchive) -> Bool { XCTFail("Unexpected commit"); return false }
        XCTAssertEqual(offline.deliver(to: accounts, commit: noWrite), .duplicate)
        let revised = WorkoutDelivery(record(id: workout.id, count: 11), identity: identity)
        let conflict = revised.deliver(to: accounts, commit: noWrite)
        XCTAssertEqual(conflict, .conflict)
        XCTAssertFalse(conflict.shouldAcknowledge)
        let wrongOwner = WorkoutDelivery(offline.workout, identity: accounts.ownership.changes.last)
        XCTAssertEqual(wrongOwner.deliver(to: accounts, commit: noWrite), .conflict)
        accounts.ownership.select("A", at: start.addingTimeInterval(180))
        accounts.removeActive()
        let deleted = offline.deliver(to: accounts, commit: noWrite)
        XCTAssertEqual(deleted, .deleted)
        XCTAssertTrue(deleted.shouldAcknowledge)
        XCTAssertFalse(deleted.shouldStartBackup(for: "B"))
        XCTAssertNil(accounts.profiles["A"])
    }

    func testMalformedIdentityAndMismatchedIDCannotBecomeLegacyDeliveries() throws {
        let workout = record()
        var packet = try WorkoutDelivery(workout, identity: nil).packet()
        let legacy = try XCTUnwrap(WorkoutDelivery(packet: packet))
        XCTAssertNil(legacy.identity)
        XCTAssertEqual(legacy.workout, workout)
        packet["identity"] = Data()
        XCTAssertNil(WorkoutDelivery(packet: packet))
        packet["identity"] = nil
        packet["id"] = UUID().uuidString
        XCTAssertNil(WorkoutDelivery(packet: packet))
    }
}
