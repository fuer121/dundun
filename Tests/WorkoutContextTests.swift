import XCTest
@testable import SquatCore

final class WorkoutContextTests: XCTestCase {
    private let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0,
                                             of: Date(timeIntervalSinceReferenceDate: 800_000_000))!

    func testSettingsRequireOneCompleteAccountAndGoalWithoutBypassingProfileGate() throws {
        let legacy = Data(#"{"changes":[{"start":1234,"owner":"A"}]}"#.utf8)
        let settings = try XCTUnwrap(WatchSettings(ownership: legacy, sets: 4, repsPerSet: 15, canTrain: true))
        XCTAssertEqual(settings.ownership.active, "A")
        XCTAssertEqual(settings.goal, DailyGoal(sets: 4, repsPerSet: 15))
        XCTAssertTrue(settings.canTrain)
        XCTAssertNil(WatchSettings(ownership: Data(), sets: 2, repsPerSet: 10, canTrain: true))
        XCTAssertNil(WatchSettings(ownership: legacy, sets: 2, repsPerSet: nil, canTrain: true))
        XCTAssertNil(WatchSettings(ownership: legacy, sets: 0, repsPerSet: 10, canTrain: true))
        for gate in [nil, false] {
            XCTAssertEqual(WatchSettings(ownership: legacy, sets: 3, repsPerSet: 20, canTrain: gate)?.canTrain, false)
        }
        let signedOut = try JSONEncoder().encode(Ownership())
        XCTAssertEqual(WatchSettings(ownership: signedOut, sets: 3, repsPerSet: 20, canTrain: true)?.canTrain, false)
    }

    func testSwitchDuringTrainingDoesNotCelebrateWithOtherAccountsReps() throws {
        var phone = AccountArchive()
        phone.ownership.select("B", at: noon.addingTimeInterval(-600))
        let previous = Workout(id: UUID(), startedAt: noon.addingTimeInterval(-500), duration: 80,
                               count: 40, detected: 40, confidence: nil)
        XCTAssertEqual(phone.receive(previous), .recorded(owner: "B"))
        phone.ownership.select("A", at: noon.addingTimeInterval(-60))
        let watch = WorkoutArchive(workouts: [previous])
        let session = try XCTUnwrap(WorkoutContext(startedAt: noon, ownership: phone.ownership,
                                                   goal: .standard, archive: watch))
        XCTAssertEqual(session.progress(current: 20).total, 20)
        phone.ownership.select("B", at: noon.addingTimeInterval(30))
        XCTAssertFalse(session.canReview(ownership: phone.ownership, canTrain: true))
        let progress = session.progress(current: 20)
        let record = session.record(count: 20, detected: 20, confidence: nil, duration: 60)
        XCTAssertEqual(phone.receive(record, identity: session.identity), .recorded(owner: "A"))
        XCTAssertEqual(phone.profiles["A"]?.workouts, [record])
        XCTAssertEqual(phone.active.workouts, [previous])
        XCTAssertEqual(progress.total, 20)
        XCTAssertFalse(progress.goalReached)
        XCTAssertEqual(progress.completion, .set(1))
    }

    func testReviewRequiresOriginalAccountAndCompleteProfileAfterRelogin() throws {
        var phone = AccountArchive()
        phone.ownership.select("A", at: noon)
        phone.active.member = MemberProfile(number: "123456789", nickname: "原用户", revision: 1)
        let session = try XCTUnwrap(WorkoutContext(startedAt: noon, ownership: phone.ownership,
                                                   goal: .standard, archive: WorkoutArchive()))
        let draft = session.record(count: 19, detected: 19, confidence: 0.9, duration: 60)
        phone.ownership.select("", at: noon.addingTimeInterval(61))
        XCTAssertFalse(session.canReview(ownership: phone.ownership, canTrain: phone.hasCompletedProfile))
        phone.ownership.select("B", at: noon.addingTimeInterval(62))
        XCTAssertFalse(phone.hasCompletedProfile)
        XCTAssertFalse(session.canReview(ownership: phone.ownership, canTrain: true))
        phone = try JSONDecoder().decode(AccountArchive.self, from: JSONEncoder().encode(phone))
        phone.ownership.select("A", at: noon.addingTimeInterval(63))
        XCTAssertFalse(session.canReview(ownership: phone.ownership, canTrain: false))
        XCTAssertTrue(session.canReview(ownership: phone.ownership, canTrain: phone.hasCompletedProfile))
        let corrected = session.record(count: 20, detected: 19, confidence: 0.9, duration: 60)
        XCTAssertEqual(draft.id, corrected.id)
        XCTAssertEqual(corrected.startedAt, noon)
        XCTAssertEqual(phone.receive(corrected, identity: session.identity), .recorded(owner: "A"))
        XCTAssertEqual(phone.active.workouts, [corrected])
    }

    func testStaleOfflineIdentityWaitsForOriginalAccountAndSurvivesReplay() throws {
        var phone = AccountArchive()
        phone.ownership.select("A", at: noon.addingTimeInterval(-600))
        phone.active.member = MemberProfile(number: "123456789", nickname: "原用户", revision: 1)
        let offline = phone.ownership
        phone.ownership.select("B", at: noon.addingTimeInterval(-120))
        phone.active.member = MemberProfile(number: "987654321", nickname: "新用户", revision: 1)
        let session = try XCTUnwrap(WorkoutContext(startedAt: noon, ownership: offline,
                                                   goal: .standard, archive: WorkoutArchive()))
        let record = session.record(count: 20, detected: 19, confidence: nil, duration: 60)
        let saved = WorkoutArchive(workouts: [record], pending: [record.id], identities: [record.id: session.identity])
        var watch = try JSONDecoder().decode(WorkoutArchive.self, from: JSONEncoder().encode(saved))
        let identity = try XCTUnwrap(watch.identities?[record.id])
        XCTAssertEqual(watch.dailyProgress(on: noon, ownership: phone.ownership, goal: .standard).total, 0)
        for expected in [WorkoutReception.awaitingReview, .duplicate] {
            XCTAssertEqual(phone.receive(record, identity: identity), expected)
            phone = try JSONDecoder().decode(AccountArchive.self, from: JSONEncoder().encode(phone))
        }
        XCTAssertNil(phone.active.awaitingReview)
        XCTAssertFalse(phone.confirmWorkout(record.id))
        XCTAssertTrue(phone.active.workouts.isEmpty)
        XCTAssertTrue(phone.profiles["A"]!.workouts.isEmpty)
        XCTAssertNil(phone.profiles[""])
        watch.pending.remove(record.id)
        XCTAssertEqual(watch.deliveryCounts(for: phone.watchOwnership).review, 0)
        phone.ownership.select("A", at: noon.addingTimeInterval(120))
        XCTAssertEqual(phone.active.awaitingReview, [record])
        let conflict = session.record(count: 21, detected: 19, confidence: nil, duration: 60)
        XCTAssertEqual(phone.receive(conflict, identity: identity), .conflict)
        XCTAssertEqual(watch.deliveryCounts(for: phone.watchOwnership).review, 1)
        let next = try XCTUnwrap(WorkoutContext(startedAt: noon.addingTimeInterval(180),
                                                ownership: phone.watchOwnership, goal: .standard, archive: watch))
        XCTAssertEqual(next.progress(current: 40).total, 40)
        XCTAssertFalse(next.progress(current: 40).goalReached)
        XCTAssertTrue(phone.confirmWorkout(record.id))
        XCTAssertFalse(phone.confirmWorkout(record.id))
        XCTAssertEqual(phone.receive(record, identity: identity), .duplicate)
        XCTAssertEqual(phone.receive(conflict, identity: identity), .conflict)
        XCTAssertNil(phone.active.awaitingReview)
        XCTAssertEqual(phone.active.workouts, [record])
        phone = try JSONDecoder().decode(AccountArchive.self, from: JSONEncoder().encode(phone))
        let refreshed = try JSONDecoder().decode(Ownership.self, from: JSONEncoder().encode(phone.watchOwnership))
        XCTAssertEqual(watch.deliveryCounts(for: refreshed).review, 0)
        XCTAssertEqual(watch.dailyProgress(on: noon, ownership: refreshed, goal: .standard).total, 20)
        XCTAssertEqual(next.progress(current: 40).total, 40) // A running session stays frozen.
        phone.ownership.select("B", at: noon.addingTimeInterval(240))
        XCTAssertNil(phone.watchOwnership.confirmedOffline)
        XCTAssertEqual(watch.dailyProgress(on: noon, ownership: phone.watchOwnership, goal: .standard).total, 0)
        phone.ownership.select("A", at: noon.addingTimeInterval(300))
        phone.removeActive()
        XCTAssertEqual(phone.receive(record, identity: identity), .deleted)
        XCTAssertNil(phone.profiles["A"])
        XCTAssertTrue(phone.profiles["B"]!.workouts.isEmpty)
    }

    func testOfflineLogoutDoesNotTurnNewWatchRecordsIntoMigratableGuestHistory() throws {
        var phone = AccountArchive()
        phone.ownership.select("A", at: noon.addingTimeInterval(-300))
        let identity = try XCTUnwrap(phone.ownership.changes.last)
        phone.ownership.select("", at: noon.addingTimeInterval(-60))
        let record = Workout(id: UUID(), startedAt: noon, duration: 40, count: 10, detected: 10, confidence: nil)
        XCTAssertEqual(phone.receive(record, identity: identity), .missingProfile)
        phone.profiles["A"] = TrainingProfile()
        XCTAssertEqual(phone.receive(record, identity: identity), .awaitingReview)
        XCTAssertTrue(phone.active.workouts.isEmpty)
        phone.ownership.select("B", at: noon.addingTimeInterval(60))
        phone.importGuest()
        XCTAssertEqual(phone.receive(record, identity: identity), .duplicate)
        XCTAssertTrue(phone.active.workouts.isEmpty)
        XCTAssertEqual(phone.profiles["A"]?.awaitingReview, [record])
    }

    func testGoalAndSavedRepsStayFixedUntilNextStart() throws {
        var timeline = Ownership()
        timeline.select("A", at: noon.addingTimeInterval(-180))
        let earlier = Workout(id: UUID(), startedAt: noon.addingTimeInterval(-120), duration: 40,
                              count: 10, detected: 9, confidence: nil)
        var watch = WorkoutArchive(workouts: [earlier])
        let session = try XCTUnwrap(WorkoutContext(startedAt: noon, ownership: timeline, goal: .standard, archive: watch))
        let newGoal = DailyGoal(sets: 2, repsPerSet: 10)
        watch.workouts.append(session.record(count: 10, detected: 10, confidence: nil, duration: 30))
        let progress = session.progress(current: 10)
        XCTAssertEqual(progress.goal, .standard)
        XCTAssertEqual(progress.total, 20)
        XCTAssertEqual(progress.completion, .set(1))
        let next = try XCTUnwrap(WorkoutContext(startedAt: noon.addingTimeInterval(60), ownership: timeline,
                                                goal: newGoal, archive: watch))
        XCTAssertTrue(next.progress(current: 0).goalReached)
        XCTAssertNil(next.progress(current: 0).completion)
        XCTAssertEqual(next.progress(current: 10).completion, .extraSet(1))
    }

    func testMidnightKeepsProgressAndCorrectedRecordOnStartDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 59))!
        let midnight = start.addingTimeInterval(60)
        var timeline = Ownership()
        timeline.select("A", at: start.addingTimeInterval(-3600))
        let previous = Workout(id: UUID(), startedAt: start.addingTimeInterval(-600), duration: 90,
                               count: 40, detected: 40, confidence: nil)
        var watch = WorkoutArchive(workouts: [previous])
        let session = try XCTUnwrap(WorkoutContext(startedAt: start, ownership: timeline, goal: .standard,
                                                   archive: watch, calendar: calendar))
        XCTAssertFalse(session.progress(current: 19).goalReached)
        XCTAssertEqual(session.progress(current: 20).completion, .dailyGoal)
        watch.workouts.append(session.record(count: 20, detected: 19, confidence: nil, duration: 120))
        XCTAssertEqual(watch.dailyProgress(on: start, ownership: timeline, goal: .standard, calendar: calendar).total, 60)
        XCTAssertEqual(watch.dailyProgress(on: midnight, ownership: timeline, goal: .standard, calendar: calendar).total, 0)
        XCTAssertEqual(TrainingHistory(watch.workouts, calendar: calendar).sessions(on: start).count, 2)
    }
}
