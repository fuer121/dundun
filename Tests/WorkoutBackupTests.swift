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

    private func response(_ workouts: [Workout]) -> WorkoutBackup.Response {
        .init(goal: 60, goalSets: 3, repsPerSet: 20, history: .full(workouts))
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
        XCTAssertEqual(Set(fields.keys), ["goal", "goalSets", "repsPerSet", "changed", "workouts", "syncVersion"])
        XCTAssertEqual(fields["syncVersion"] as? Int, 2)
        let legacy = WorkoutBackup.Response(goal: 60, goalSets: nil, repsPerSet: nil, history: .full(accounts.active.workouts))
        let updated = try XCTUnwrap(backup.applying(legacy, to: accounts))
        XCTAssertEqual(updated.active.dailyGoal, accounts.active.dailyGoal)
        XCTAssertFalse(updated.active.changed)
    }

    @MainActor
    func testMoreUploadsDoNotDependOnMoreDownloads() async throws {
        let initial = (0...500).map(record).reversed()
        let arriving = record(600)
        var phone = account(Array(initial))
        var batches = [Int]()
        try await WorkoutBackup.synchronize(owner: "A", snapshot: { phone }, send: { request in
            batches.append(request.workouts.count)
            if batches.count == 2 {
                XCTAssertEqual(phone.receive(arriving), .recorded(owner: "A"))
                phone.active.dailyGoal = DailyGoal(sets: 4, repsPerSet: 9)
                phone.active.changed = true
            }
            if batches.count == 3 {
                XCTAssertEqual(request.workouts, [arriving])
                XCTAssertTrue(request.changed)
                XCTAssertEqual(request.goal, 36)
                return .init(profile: self.member, goal: 36, goalSets: 4, repsPerSet: 9,
                             history: .page([arriving], confirmedIDs: [arriving.id], nextCursor: "3", hasMore: false))
            }
            return self.page(request.workouts, confirmed: request.workouts.map(\.id), next: String(batches.count))
        }, commit: { phone = $0; return true })
        XCTAssertEqual(batches, [500, 1, 1])
        XCTAssertEqual(phone.active.uploaded.count, 502)
        XCTAssertEqual(phone.active.syncCursor, "3")
        XCTAssertFalse(phone.active.changed)
    }

    private func page(_ changes: [Workout], confirmed: [UUID] = [], next: String?, more: Bool = false) -> WorkoutBackup.Response {
        .init(profile: member, goal: 60, goalSets: 3, repsPerSet: 20,
              history: .page(changes, confirmedIDs: confirmed, nextCursor: next, hasMore: more))
    }

    @MainActor
    func testUpgradeAndRestoreKeepReceiptsSeparateFromDownloadProgress() async throws {
        let old = record(10), local = record(20), late = record(-5), review = record(30)
        var phone = account([local, old])
        phone.active.uploaded = [old.id]
        phone.active.awaitingReview = [review]
        let data = try JSONEncoder().encode(phone)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("syncCursor"))
        phone = try JSONDecoder().decode(AccountArchive.self, from: data)
        var requests = 0
        try await WorkoutBackup.synchronize(owner: "A", snapshot: { phone }, send: { request in
            requests += 1
            XCTAssertEqual(request.syncVersion, 2)
            if requests == 1 {
                XCTAssertNil(request.cursor)
                XCTAssertEqual(request.workouts, [local])
                // Our upload was accepted, but its row sorts after the first download page.
                return self.page([old, review], confirmed: [local.id], next: "first", more: true)
            }
            XCTAssertEqual(requests, 2)
            XCTAssertEqual(request.cursor, "first")
            XCTAssertEqual(request.workouts, [])
            XCTAssertEqual(phone.active.uploaded, [old.id, local.id])
            return self.page([late, local], next: "second")
        }, commit: { phone = $0; return true })
        XCTAssertEqual(requests, 2)
        XCTAssertEqual(phone.active.workouts, [local, old, late])
        XCTAssertEqual(phone.active.awaitingReview, [review])
        XCTAssertEqual(phone.active.uploaded, [old.id, local.id, late.id])
        try await WorkoutBackup.synchronize(owner: "A", snapshot: { phone }, send: { request in
            XCTAssertEqual(request.cursor, "second")
            XCTAssertTrue(request.workouts.isEmpty)
            return self.page([], next: "second")
        }, commit: { _ in XCTFail("An unchanged page must not rewrite the archive"); return false })
        XCTAssertTrue(phone.confirmWorkout(review.id))
        XCTAssertEqual(WorkoutBackup(accounts: phone, owner: "A")?.request.workouts, [review])
    }

    @MainActor
    func testFailedWriteAndDisconnectResumeAtLastDurablePage() async throws {
        let file = WorkoutArchiveFile(url: URL.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: file.url) }
        let local = (0...500).map(record), remote = record(-1)
        var phone = account(local)
        func save(_ next: AccountArchive) -> Bool {
            do { try file.write(WorkoutArchive(accounts: next)); phone = next; return true }
            catch { XCTFail("Unexpected disk error"); return false }
        }
        let last = try XCTUnwrap(local.last)
        var writes = 0
        do {
            try await WorkoutBackup.synchronize(owner: "A", snapshot: { phone }, send: { request in
                if request.cursor == nil {
                    XCTAssertEqual(request.workouts.count, 500)
                    return self.page(request.workouts, confirmed: request.workouts.map(\.id), next: "saved", more: true)
                }
                XCTAssertEqual(request.workouts, [last])
                return self.page([remote, last], confirmed: [last.id], next: "unsaved")
            }, commit: { next in
                writes += 1
                return writes == 1 && save(next)
            })
            XCTFail("A failed write must stop pagination")
        } catch WorkoutBackup.Failure.storage {}
        XCTAssertEqual(writes, 2)
        phone = try XCTUnwrap(file.read().accounts)
        XCTAssertEqual(phone.active.syncCursor, "saved")
        XCTAssertEqual(phone.active.uploaded.count, 500)
        XCTAssertEqual(phone.active.workouts.count, 501)
        for offline in [true, false] {
            do {
                try await WorkoutBackup.synchronize(owner: "A", snapshot: { phone }, send: { request in
                    XCTAssertEqual(request.cursor, "saved")
                    XCTAssertEqual(request.workouts, [last])
                    if offline { throw URLError(.networkConnectionLost) }
                    return self.page([remote, last], confirmed: [last.id], next: "complete")
                }, commit: save)
                XCTAssertFalse(offline)
            } catch is URLError { XCTAssertTrue(offline) }
            phone = try XCTUnwrap(file.read().accounts)
            XCTAssertEqual(phone.active.syncCursor, offline ? "saved" : "complete")
        }
        XCTAssertEqual(phone.active.pendingBackupCount, 0)
        XCTAssertEqual(phone.active.workouts.count, 502)
        XCTAssertEqual(phone.active.workouts.last, remote)
    }

    @MainActor
    func testInvalidCursorResetsOnlyItsOwnerAndSwitchDuringRetryDiscardsResponse() async throws {
        let saved = record(1), pending = record(2), other = record(3)
        var phone = account([pending, saved])
        phone.active.uploaded = [saved.id]
        phone.active.syncCursor = "expired"
        let b = TrainingProfile(member: member, workouts: [other], uploaded: [other.id], syncCursor: "B")
        phone.profiles["B"] = b
        var calls = 0
        try await WorkoutBackup.synchronize(owner: "A", snapshot: { phone }, send: { request in
            calls += 1
            XCTAssertEqual(request.workouts, [pending])
            if calls == 1 {
                XCTAssertEqual(request.cursor, "expired")
                throw WorkoutBackup.Failure.expiredCursor
            }
            XCTAssertNil(request.cursor)
            XCTAssertEqual(phone.active.uploaded, [saved.id])
            XCTAssertEqual(phone.profiles["B"], b)
            phone.ownership.select("B")
            return self.page([pending], confirmed: [pending.id], next: "wrong-account", more: true)
        }, commit: { phone = $0; return true })
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(phone.active, b)
        phone.ownership.select("A")
        XCTAssertNil(phone.active.syncCursor)
        XCTAssertEqual(phone.active.workouts, [pending, saved])
        XCTAssertEqual(phone.active.uploaded, [saved.id])
        try await WorkoutBackup.synchronize(owner: "A", snapshot: { phone }, send: { _ in
            self.page([saved, pending], confirmed: [pending.id], next: "recovered")
        }, commit: { phone = $0; return true })
        XCTAssertEqual(phone.active.syncCursor, "recovered")
        XCTAssertEqual(phone.active.uploaded, [saved.id, pending.id])
    }

    @MainActor
    func testLegacyServiceAndExplicitFallbackClearCursorOnlyWithFullCommit() async throws {
        let saved = record(0), pending = record(1)
        for incremental in [true, false] {
            var phone = account([pending, saved])
            phone.active.uploaded = [saved.id]
            phone.active.syncCursor = "last-page"
            try await WorkoutBackup.synchronize(owner: "A", incremental: incremental, snapshot: { phone }, send: { request in
                let json = try JSONEncoder().encode(request)
                let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
                XCTAssertEqual(fields["syncVersion"] as? Int, incremental ? 2 : nil)
                XCTAssertEqual(fields["cursor"] as? String, incremental ? "last-page" : nil)
                XCTAssertEqual(request.workouts, [pending])
                let body = try JSONEncoder().encode([pending, saved])
                let response = Data("{\"goal\":60,\"workouts\":".utf8) + body + Data("}".utf8)
                return try JSONDecoder().decode(WorkoutBackup.Response.self, from: response)
            }, commit: { phone = $0; return true })
            XCTAssertNil(phone.active.syncCursor)
            XCTAssertEqual(phone.active.uploaded, [saved.id, pending.id])
            XCTAssertTrue(try XCTUnwrap(WorkoutBackup(accounts: phone, owner: "A")).request.workouts.isEmpty)
        }
    }

    func testBadPagesNeverAcknowledgeAnUnrelatedWorkoutOrSkipChanges() throws {
        let pending = record(0), another = record(1)
        var phone = account([pending])
        phone.active.syncCursor = "last"
        let step = try XCTUnwrap(WorkoutBackup(accounts: phone, owner: "A"))
        let conflict = Workout(id: pending.id, startedAt: start, duration: 30, count: 15, detected: 9, confidence: nil)
        for invalid in [page([pending], next: "new"), page([], confirmed: [another.id], next: "last"),
                        page([conflict], confirmed: [pending.id], next: "new"),
                        page([pending], confirmed: [pending.id], next: nil),
                        page([pending], confirmed: [pending.id], next: "last", more: true),
                        page([], confirmed: [pending.id], next: "new"),
                        page([], confirmed: [pending.id], next: "last", more: true)] {
            XCTAssertNil(step.applying(invalid, to: phone))
        }
        for invalid in [#"{"goal":60,"workouts":[],"syncVersion":2}"#,
                        #"{"goal":60,"workouts":[],"changes":[]}"#,
                        #"{"goal":60,"syncVersion":2,"hasMore":true,"changes":[]}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(WorkoutBackup.Response.self, from: Data(invalid.utf8)))
        }
        phone.active.syncCursor = "already-advanced"
        XCTAssertNil(step.applying(page([pending], confirmed: [pending.id], next: "new"), to: phone))
    }
}
