import XCTest
@testable import SquatCore

final class WatchWorkoutResultTests: XCTestCase {
    private func session(saved: Int = 0, goal: DailyGoal = .standard) throws -> WorkoutContext {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var ownership = Ownership()
        ownership.select("A", at: start.addingTimeInterval(-120))
        let earlier = Workout(id: UUID(), startedAt: start.addingTimeInterval(-60), duration: 50,
                              count: saved, detected: saved, confidence: nil)
        let archive = WorkoutArchive(workouts: saved > 0 ? [earlier] : [])
        return try XCTUnwrap(WorkoutContext(startedAt: start, ownership: ownership, goal: goal, archive: archive))
    }

    func testConfirmedCountDeterminesFirstGoalCrossingEvenBetweenSetBoundaries() throws {
        let cases: [(saved: Int, confirmed: Int, total: Int, kind: WatchWorkoutResult.Kind)] = [
            (0, 20, 20, .completed), (40, 19, 59, .completed), (40, 20, 60, .reachedGoal),
            (40, 25, 65, .reachedGoal), (60, 10, 70, .extra), (70, 10, 80, .extra)
        ]
        for sample in cases {
            let context = try session(saved: sample.saved)
            let record = context.record(count: sample.confirmed, detected: 20, confidence: nil, duration: 45)
            let result = try XCTUnwrap(WatchWorkoutResult(context: context, record: record, readings: nil))
            XCTAssertEqual(result.kind, sample.kind)
            XCTAssertEqual(result.progress.current, sample.confirmed)
            XCTAssertEqual(result.progress.total, sample.total)
        }
    }

    func testNewSessionContinuesSetButCannotReuseEarlierReadingsOrRecord() throws {
        let first = try session()
        let readings = WatchWorkoutReadings(workoutID: first.id, heartRate: 128, activeKilocalories: 6.4,
                                            averageHeartRate: 117)
        let next = try session(saved: 10, goal: DailyGoal(sets: 1, repsPerSet: 20))
        XCTAssertNil(readings.forWorkout(next.id))
        XCTAssertEqual(next.progress(current: 0).repsInSet, 10)
        let record = next.record(count: 10, detected: 10, confidence: nil, duration: 32)
        XCTAssertNil(WatchWorkoutResult(context: first, record: record, readings: readings))
        let result = try XCTUnwrap(WatchWorkoutResult(context: next, record: record, readings: readings))
        XCTAssertEqual(result.kind, .reachedGoal)
        XCTAssertEqual(result.progress.current, 10)
        XCTAssertNil(result.averageHeartRate)
        XCTAssertNil(result.activeKilocalories)
    }

    func testSetRolloverKeepsSessionTotalAndResultUsesAverageNotCurrentPulse() throws {
        let context = try session()
        let readings = WatchWorkoutReadings(workoutID: context.id, heartRate: 128, activeKilocalories: 6.4,
                                            averageHeartRate: 117)
        XCTAssertEqual(context.progress(current: 20).repsInSet, 20)
        let record = context.record(count: 21, detected: 21, confidence: nil, duration: 65)
        let result = try XCTUnwrap(WatchWorkoutResult(context: context, record: record, readings: readings))
        XCTAssertEqual(result.progress.repsInSet, 1)
        XCTAssertEqual(result.progress.current, 21)
        XCTAssertEqual(result.activeKilocalories, 6.4)
        XCTAssertEqual(result.averageHeartRate, 117)
        XCTAssertEqual(result.duration, 65)
    }

    func testResultIncludesRestButNotReviewEvenWhenFinishingPaused() throws {
        for finishPaused in [false, true] {
            let context = try session()
            var clock = WorkoutTiming(start: context.startedAt, uptime: 100)
            clock.pause(at: 110)
            if !finishPaused { clock.resume(at: 130) }
            clock.finish(at: 140)
            let record = context.record(count: 10, detected: 9, confidence: nil, duration: clock.elapsed(at: 160))
            let result = try XCTUnwrap(WatchWorkoutResult(context: context, record: record, readings: nil))
            XCTAssertEqual(result.duration, 40)
            XCTAssertEqual(result.progress.current, 10)
            XCTAssertEqual(clock.pauses.first?.duration, finishPaused ? 30 : 20)
        }
    }

    func testShortSessionNeedsNoReadingsAndMissingValuesStayIndependent() throws {
        let context = try session()
        let record = context.record(count: 1, detected: 0, confidence: nil, duration: 2)
        let short = try XCTUnwrap(WatchWorkoutResult(context: context, record: record, readings: nil))
        XCTAssertNil(short.averageHeartRate)
        XCTAssertNil(short.activeKilocalories)
        let partial = WatchWorkoutReadings(workoutID: context.id, heartRate: 128, activeKilocalories: 0)
        let result = try XCTUnwrap(WatchWorkoutResult(context: context, record: record, readings: partial))
        XCTAssertNil(result.averageHeartRate)
        XCTAssertEqual(result.activeKilocalories, 0)
        let invalid = WatchWorkoutReadings(workoutID: context.id, heartRate: .nan, activeKilocalories: -1,
                                           averageHeartRate: 0)
        XCTAssertNil(invalid.heartRate)
        XCTAssertNil(invalid.activeKilocalories)
        XCTAssertNil(invalid.averageHeartRate)
    }
}
