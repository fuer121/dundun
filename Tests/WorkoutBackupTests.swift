import XCTest
@testable import SquatCore

final class WorkoutBackupTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let member = MemberProfile(number: "123456789", nickname: "晨练", revision: 1)

    private func record(_ offset: Int) -> Workout {
        Workout(id: UUID(), startedAt: start.addingTimeInterval(Double(offset * 60)),
                duration: 30, count: 10, detected: 9, confidence: nil)
    }

    private func account(_ workouts: [Workout]) -> AccountArchive {
        var accounts = AccountArchive()
        accounts.ownership.select("A", at: start)
        accounts.active = TrainingProfile(member: member, workouts: workouts)
        return accounts
    }

    private func response(_ workouts: [Workout]) -> WorkoutBackup.Payload {
        .init(goal: 60, goalSets: 3, repsPerSet: 20, workouts: workouts)
    }

    func testBackupRetriesFromDiskWithoutAnotherWatchDelivery() throws {
        let file = WorkoutArchiveFile(url: URL.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: file.url) }
        let sessions = [record(2), record(0)]
        try file.write(WorkoutArchive(accounts: account(sessions)))
        let saved = try XCTUnwrap(file.read().accounts)
        let first = try XCTUnwrap(WorkoutBackup(accounts: saved, owner: "A"))
        XCTAssertEqual(first.request.workouts, sessions)
        // The server accepted both, but the app exited before saving its response.
        let accepted = try XCTUnwrap(first.applying(response(sessions), to: saved))
        XCTAssertEqual(accepted.active.pendingBackupCount, 0)
        let reopened = try XCTUnwrap(file.read().accounts)
        let retry = try XCTUnwrap(WorkoutBackup(accounts: reopened, owner: "A"))
        XCTAssertEqual(retry.request.workouts, sessions)
        let next = try XCTUnwrap(retry.applying(response(sessions.reversed()), to: reopened))
        try file.write(WorkoutArchive(accounts: next))
        let restored = try XCTUnwrap(file.read().accounts)
        XCTAssertEqual(restored.active.workouts, sessions)
        XCTAssertEqual(restored.active.pendingBackupCount, 0)
        XCTAssertEqual(WorkoutBackup(accounts: restored, owner: "A")?.request.workouts, [])
    }

    func testOnlyConfirmedWorkoutsEnterBatchesAndReviewSurvivesRestore() throws {
        let pending = record(1)
        var accounts = account([record(0)])
        accounts.active.awaitingReview = [pending]
        let backup = try XCTUnwrap(WorkoutBackup(accounts: accounts, owner: "A"))
        XCTAssertEqual(backup.request.workouts, accounts.active.workouts)
        let fromAnotherPhone = record(2)
        let history = accounts.active.workouts + [pending, fromAnotherPhone]
        let restored = try XCTUnwrap(backup.applying(response(history), to: accounts))
        XCTAssertEqual(restored.active.workouts, [fromAnotherPhone] + accounts.active.workouts)
        XCTAssertFalse(restored.active.uploaded.contains(pending.id))
        accounts = restored
        XCTAssertTrue(accounts.confirmWorkout(pending.id))
        XCTAssertEqual(WorkoutBackup(accounts: accounts, owner: "A")?.request.workouts, [pending])
    }

    func testBatchContinuationKeepsConcurrentDeliveryGoalAndNewerProfile() throws {
        let sessions = (0...500).map(record).reversed()
        var accounts = account(Array(sessions))
        let backup = try XCTUnwrap(WorkoutBackup(accounts: accounts, owner: "A"))
        XCTAssertEqual(backup.request.workouts.count, 500)
        let latest = record(501)
        XCTAssertEqual(accounts.receive(latest), .recorded(owner: "A"))
        accounts.active.dailyGoal = DailyGoal(sets: 4, repsPerSet: 10)
        accounts.active.changed = true
        accounts.active.member = MemberProfile(number: member.number, nickname: "新昵称", revision: 2)
        var result = response(backup.request.workouts)
        result.profile = member
        let updated = try XCTUnwrap(backup.applying(result, to: accounts))
        XCTAssertEqual(updated.active.member, accounts.active.member)
        let next = try XCTUnwrap(WorkoutBackup(accounts: updated, owner: "A"))
        XCTAssertEqual(next.request.goal, 40)
        XCTAssertEqual(next.request.changed, true)
        XCTAssertEqual(next.request.workouts, [latest, try XCTUnwrap(sessions.last)])
    }

    func testStaleAccountMissingProfileAndIncompleteOrConflictingResponses() throws {
        let local = record(0)
        var accounts = account([local])
        let backup = try XCTUnwrap(WorkoutBackup(accounts: accounts, owner: "A"))
        let conflict = Workout(id: local.id, startedAt: start, duration: 30, count: 11, detected: 9, confidence: nil)
        XCTAssertNil(backup.applying(response([]), to: accounts))
        XCTAssertNil(backup.applying(response([conflict]), to: accounts))
        XCTAssertNil(backup.applying(response([local, conflict]), to: accounts))
        XCTAssertEqual(accounts.active.pendingBackupCount, 1)
        accounts.ownership.select("B", at: start.addingTimeInterval(60))
        accounts.active.member = MemberProfile(number: "987654321", nickname: "", revision: 0)
        XCTAssertNil(WorkoutBackup(accounts: accounts, owner: "B"))
        accounts.active.member = MemberProfile(number: "987654321", nickname: "晚练", revision: 1)
        XCTAssertNil(WorkoutBackup(accounts: accounts, owner: "A"))
        XCTAssertNil(backup.applying(response([local]), to: accounts))
        XCTAssertTrue(accounts.active.workouts.isEmpty)
    }

    func testLegacyResponsePreservesCustomSplitAndNoIdentityLeavesPhone() throws {
        var accounts = account([record(0)])
        accounts.active.dailyGoal = DailyGoal(sets: 4, repsPerSet: 15)
        accounts.active.changed = true
        let backup = try XCTUnwrap(WorkoutBackup(accounts: accounts, owner: "A"))
        let data = try JSONEncoder().encode(backup.request)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["goal", "goalSets", "repsPerSet", "changed", "workouts"])
        let legacy = WorkoutBackup.Payload(goal: 60, goalSets: nil, repsPerSet: nil, workouts: accounts.active.workouts)
        let updated = try XCTUnwrap(backup.applying(legacy, to: accounts))
        XCTAssertEqual(updated.active.dailyGoal, accounts.active.dailyGoal)
        XCTAssertFalse(updated.active.changed)
    }
}
