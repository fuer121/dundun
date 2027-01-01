import XCTest
@testable import SquatCore

final class WorkoutHealthTests: XCTestCase {
    private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var owner: Ownership.Change { .init(start: date, owner: "A") }
    private var record: Workout {
        Workout(id: UUID(), startedAt: date, duration: 30, count: 20, detected: 19, confidence: nil)
    }

    func testChoiceIsExplicitAccountBoundAndRevocableDuringReview() {
        let on = HealthChoice(owner: "A", enabled: true, changedAt: date)
        let off = HealthChoice(owner: "A", enabled: false, changedAt: date.addingTimeInterval(1))
        let again = HealthChoice(owner: "A", enabled: true, changedAt: date.addingTimeInterval(2))
        XCTAssertNil(HealthChoice.received(nil, for: "A", replacing: nil)) // Build 7
        XCTAssertNil(HealthChoice.received(Data(), for: "A", replacing: nil))
        XCTAssertEqual(HealthChoice.received(on.packetData, for: "A", replacing: nil), on)
        XCTAssertNil(HealthChoice.received(on.packetData, for: "B", replacing: nil))
        XCTAssertNil(HealthChoice.received(on.packetData, for: "A", replacing: off))
        XCTAssertNil(HealthChoice.received(on.packetData, for: "A", replacing: on))
        XCTAssertEqual(HealthChoice.received(off.packetData, for: "A", replacing: on), off)
        let tie = HealthChoice(owner: "A", enabled: false, changedAt: date)
        XCTAssertEqual(HealthChoice.received(tie.packetData, for: "A", replacing: on), tie)
        XCTAssertNil(HealthChoice.received(on.packetData, for: "A", replacing: tie))
        XCTAssertTrue(on.permitsWrite(for: owner, current: on, authorized: true))
        XCTAssertFalse(on.permitsWrite(for: owner, current: nil, authorized: true))
        XCTAssertFalse(off.permitsWrite(for: owner, current: off, authorized: true))
        XCTAssertFalse(on.permitsWrite(for: owner, current: on, authorized: false))
        XCTAssertFalse(on.permitsWrite(for: owner, current: off, authorized: true))
        XCTAssertFalse(on.permitsWrite(for: owner, current: again, authorized: true))
        XCTAssertFalse(on.permitsWrite(for: .init(start: date, owner: "B"), current: on, authorized: true))
    }

    func testTwoPausesEndingWhilePausedAndWaitingForReview() {
        var timing = WorkoutTiming(start: date, uptime: 100)
        timing.pause(at: 110)
        timing.pause(at: 115) // late session callback
        XCTAssertEqual(timing.elapsed(at: 120), 10)
        timing.resume(at: 130)
        timing.resume(at: 131)
        timing.pause(at: 150)
        timing.finish(at: 160)
        timing.finish(at: 220)
        XCTAssertEqual(timing.end, date.addingTimeInterval(60))
        XCTAssertEqual(timing.elapsed(at: 260), 30)
        XCTAssertEqual(timing.pauses, [DateInterval(start: date.addingTimeInterval(10), duration: 20),
                                       DateInterval(start: date.addingTimeInterval(50), duration: 10)])
    }

    func testBuild7ArchiveAndSkippedOrFailedSavesNeverQueueHealth() throws {
        let legacy = try JSONDecoder().decode(WorkoutArchive.self, from: Data(#"{"workouts":[],"pending":[]}"#.utf8))
        var archive = legacy
        let workout = record
        XCTAssertEqual(legacy.saveForDelivery(workout, identity: owner, health: .unconfirmed) { _ in false }, .failed)
        XCTAssertEqual(legacy.saveForDelivery(workout, identity: owner) { archive = $0; return true }, .inserted)
        XCTAssertEqual(archive.saveForDelivery(workout, identity: owner, health: .unconfirmed) { _ in
            XCTFail("Do not backfill"); return false
        }, .duplicate)
        XCTAssertNil(archive.healthWrites)
        XCTAssertEqual(archive.pending, [workout.id])
    }

    func testThreeIndependentAttemptsSurviveRestartAndReceiptsWithoutReplaying() throws {
        var archive = WorkoutArchive()
        let workouts = [record, record, record]
        func commit(_ next: WorkoutArchive) -> Bool { archive = next; return true }
        for workout in workouts {
            XCTAssertEqual(archive.saveForDelivery(workout, identity: owner, health: .unconfirmed, commit: commit), .inserted)
            let packet = try WorkoutDelivery(workout, identity: owner).packet()
            XCTAssertEqual(Set(packet.keys), ["workout", "identity", "id"])
            XCTAssertEqual(try XCTUnwrap(WorkoutDelivery(packet: packet)).workout, workout)
        }
        archive = try JSONDecoder().decode(WorkoutArchive.self, from: JSONEncoder().encode(archive))
        let ids = workouts.map(\.id)
        XCTAssertEqual(Set(ids.map(HealthWrite.syncIdentifier)).count, 3)
        XCTAssertEqual(archive.healthIDs(.unconfirmed, owner: "A"), Set(ids))
        XCTAssertTrue(archive.healthIDs(.unconfirmed, owner: "B").isEmpty)
        XCTAssertEqual(archive.saveForDelivery(workouts[0], identity: owner, health: .unconfirmed, commit: commit), .duplicate)
        XCTAssertTrue(archive.acknowledge(ids[0], commit: commit))
        XCTAssertFalse(archive.resolveHealth([ids[0]], as: .saved) { _ in false })
        XCTAssertEqual(archive.healthWrites?[ids[0]], .unconfirmed)
        XCTAssertTrue(archive.resolveHealth([ids[0]], as: .saved, commit: commit))
        XCTAssertTrue(archive.resolveHealth([ids[0], ids[1]], as: .failed, commit: commit))
        XCTAssertTrue(archive.resolveHealth([], as: .saved, commit: commit)) // no visible match is not failure
        XCTAssertEqual(archive.healthIDs(.saved, owner: "A"), [ids[0]])
        XCTAssertEqual(archive.healthIDs(.failed, owner: "A"), [ids[1]])
        XCTAssertEqual(archive.healthIDs(.unconfirmed, owner: "A"), [ids[2]])
        XCTAssertEqual(archive.pending, [ids[1], ids[2]])
        XCTAssertEqual(archive.workouts.reduce(0) { $0 + $1.count }, 60)
    }
}
