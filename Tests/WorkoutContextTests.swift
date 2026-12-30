import XCTest
@testable import SquatCore

final class WorkoutContextTests: XCTestCase {
    private let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0,
                                             of: Date(timeIntervalSinceReferenceDate: 800_000_000))!

    func testSwitchDuringTrainingDoesNotCelebrateWithOtherAccountsReps() throws {
        var phone = AccountArchive()
        phone.ownership.select("B", at: noon.addingTimeInterval(-600))
        let previous = Workout(id: UUID(), startedAt: noon.addingTimeInterval(-500), duration: 80,
                               count: 40, detected: 40, confidence: nil)
        XCTAssertTrue(phone.receive(previous))
        phone.ownership.select("A", at: noon.addingTimeInterval(-60))
        let watch = WorkoutArchive(workouts: [previous])
        let session = try XCTUnwrap(WorkoutContext(startedAt: noon, ownership: phone.ownership,
                                                   goal: .standard, archive: watch))
        XCTAssertEqual(session.progress(current: 20).total, 20)
        phone.ownership.select("B", at: noon.addingTimeInterval(30))
        XCTAssertFalse(session.canReview(ownership: phone.ownership, canTrain: true))
        let progress = session.progress(current: 20)
        let record = session.record(count: 20, detected: 20, confidence: nil, duration: 60)
        XCTAssertTrue(phone.receive(record))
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
        XCTAssertTrue(phone.receive(corrected))
        XCTAssertEqual(phone.active.workouts, [corrected])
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
