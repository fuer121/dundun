import XCTest
@testable import SquatCore

final class HistoryTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    func testMondayFirstLeapMonthAndWeekAcrossMonthBoundary() {
        let date = calendar.date(from: DateComponents(year: 2024, month: 2, day: 29))!
        let history = TrainingHistory([], calendar: calendar)
        let days = history.days(inMonthOf: date)
        XCTAssertEqual(days.count, 32)
        XCTAssertEqual(days.compactMap { $0 }.last, date)
        XCTAssertEqual(history.week(around: date).map { calendar.component(.day, from: $0) }, [26, 27, 28, 29, 1, 2, 3])
    }

    func testSessionBelongsToLocalStartDayAndUsesConfirmedCount() throws {
        let date = calendar.date(from: DateComponents(year: 2026, month: 5, day: 1, hour: 23, minute: 59))!
        let workout = Workout(id: UUID(), startedAt: date, duration: 124, count: 11, detected: 10, confidence: 0.8)
        let wire = try JSONEncoder().encode(workout)
        let history = TrainingHistory([try JSONDecoder().decode(Workout.self, from: wire)], calendar: calendar)
        XCTAssertEqual(history.sessions(on: date).first?.count, 11)
        XCTAssertEqual(history.sessions(on: date).first?.duration.clockText, "02:04")
        XCTAssertTrue(history.sessions(on: date.addingTimeInterval(120)).isEmpty)
        XCTAssertEqual(TimeInterval(3671).clockText, "1:01:11")
    }

    func testInvalidDataCannotInflateDashboard() {
        XCTAssertFalse(Workout(id: UUID(), startedAt: Date(), duration: .infinity, count: 5, detected: 2, confidence: nil).isValid)
        XCTAssertFalse(Workout(id: UUID(), startedAt: Date(), duration: 11, count: 2, detected: 2, confidence: 9).isValid)
    }
}
