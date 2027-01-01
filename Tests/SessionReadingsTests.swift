import XCTest
@testable import SquatCore

final class SessionReadingsTests: XCTestCase {
    private let workout = Workout(id: UUID(), startedAt: Date(timeIntervalSince1970: 1_700_000_000),
                                  duration: 45, count: 19, detected: 21, confidence: nil)

    private func time(_ seconds: Double) -> Date { workout.startedAt.addingTimeInterval(seconds) }

    private func readings(_ values: [(Double, Double)], energy: Double? = nil) -> SessionReadings {
        SessionReadings(workout: workout, owner: "a", activeKilocalories: energy, endedAt: time(50),
                        pauses: [DateInterval(start: time(20), end: time(25))],
                        pulses: values.map { .init(time: time($0.0), bpm: $0.1) })
    }

    func testPauseBreaksEvenCloselySpacedSamplesAndExcludesRestAndReviewFromStats() {
        let result = readings([(-1, 200), (19, 120), (10, 100), (15, 110), (20, 250), (24, 225),
                               (25, 130), (29, 140), (32, 150), (50, 215), (65, 220)])
        XCTAssertEqual(result.elapsed, 50)
        XCTAssertEqual(result.pauses, [20..<25])
        XCTAssertEqual(result.segments.map { $0.map(\.bpm) }, [[100, 110, 120], [130, 140, 150]])
        XCTAssertEqual(result.average, 125)
        XCTAssertEqual(result.peak, 150)
        XCTAssertNil(result.activeKilocalories)
    }

    func testGapsAndSparseSamplesDoNotCreateATrend() {
        let result = readings([(0, 85), (3, 95), (14, 105), (39, 115)])
        XCTAssertEqual(result.segments.map(\.count), [2, 1, 1])
        XCTAssertNil(result.average)
        XCTAssertNil(result.peak)
        let interrupted = readings([(0, 90), (3, 95), (15, 100), (25, 115), (30, 120), (40, 125)])
        XCTAssertEqual(interrupted.segments.map(\.count), [2, 1, 3])
    }

    func testMissingAndInvalidReadingsAreIndependentOfEnergy() {
        let result = readings([(1, .nan), (3, -5), (5, 0), (7, .infinity), (21, 120)], energy: 4.5)
        XCTAssertTrue(result.segments.isEmpty)
        XCTAssertNil(result.average)
        XCTAssertEqual(result.activeKilocalories, 4.5)
        XCTAssertNil(readings([], energy: .infinity).activeKilocalories)
        XCTAssertEqual(readings([(2, 89)]).segments.first?.first?.bpm, 89)
    }

    func testEnergyCanArriveBeforeTheTimelineWithoutGuessingAnEndTime() {
        let result = SessionReadings(workout: workout, owner: "a", activeKilocalories: 1.5,
                                     endedAt: nil, pauses: [], pulses: [.init(time: time(2), bpm: 120)])
        XCTAssertTrue(result.segments.isEmpty)
        XCTAssertEqual(result.activeKilocalories, 1.5)
    }

    func testIdenticalTimesNeverMatchAnotherSessionOrOwner() throws {
        let other = Workout(id: UUID(), startedAt: workout.startedAt, duration: workout.duration,
                            count: workout.count, detected: workout.detected, confidence: nil)
        let result = readings([(2, 95)], energy: 2)
        let restored = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(workout))
        XCTAssertTrue(result.matches(restored, activeOwner: "a"))
        XCTAssertFalse(result.matches(other, activeOwner: "a"))
        XCTAssertFalse(result.matches(workout, activeOwner: "b"))
        XCTAssertFalse(result.matches(workout, activeOwner: ""))
    }
}
