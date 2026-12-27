import XCTest
@testable import SquatCore

final class AccountArchiveTests: XCTestCase {
    func testLegacyProfileKeepsItsGoalAndWorkoutsWithoutSplitKeys() throws {
        let data = Data("""
        {"workouts":[{"id":"01234567-89AB-CDEF-0123-456789ABCDEF","startedAt":1234,"duration":30,"count":12,"detected":11}],
         "goal":85,"companion":"duck","backup":true,"changed":false,"uploaded":[]}
        """.utf8)
        let profile = try JSONDecoder().decode(TrainingProfile.self, from: data)
        XCTAssertEqual(profile.workouts.first?.count, 12)
        let updated = try JSONEncoder().encode(profile)
        XCTAssertNil((try JSONSerialization.jsonObject(with: updated) as? [String: Any])?["companion"])
        XCTAssertEqual(profile.dailyGoal.total, 85)
        XCTAssertEqual(TrainingProfile().dailyGoal, DailyGoal(sets: 3, repsPerSet: 20))
        for total in stride(from: 5, through: 500, by: 5) {
            let plan = TrainingProfile(workouts: [], goal: total).dailyGoal
            XCTAssertEqual(plan.total, total)
            XCTAssertTrue(DailyGoal.setRange.contains(plan.sets))
            XCTAssertTrue(DailyGoal.repRange.contains(plan.repsPerSet))
        }
    }

    func testCustomSplitSurvivesImportAndDoesNotLeakAcrossAccounts() throws {
        var archive = AccountArchive()
        let custom = DailyGoal(sets: 4, repsPerSet: 15)
        archive.active.dailyGoal = custom
        archive.ownership.select("A")
        archive.importGuest()
        archive = try JSONDecoder().decode(AccountArchive.self, from: JSONEncoder().encode(archive))
        XCTAssertEqual(archive.active.dailyGoal, custom)
        archive.ownership.select("")
        XCTAssertEqual(archive.active.dailyGoal, DailyGoal(sets: 3, repsPerSet: 20))
    }

    func testRestoreRequiresACompleteConsistentSplit() {
        XCTAssertEqual(DailyGoal.restore(total: 36, sets: 3, repsPerSet: 12), DailyGoal(sets: 3, repsPerSet: 12))
        XCTAssertNil(DailyGoal.restore(total: 60, sets: 3, repsPerSet: nil))
        XCTAssertNil(DailyGoal.restore(total: 60, sets: 3, repsPerSet: 12))
        XCTAssertNil(DailyGoal.restore(total: 60, sets: .max, repsPerSet: 20))
    }

    func testLateDeliveryAndDeletion() throws {
        var archive = AccountArchive()
        let start = Date.now
        archive.ownership.select("A", at: start)
        archive.ownership.select("B", at: start.addingTimeInterval(10))
        let record = Workout(id: UUID(), startedAt: start, duration: 20, count: 5, detected: 4, confidence: nil)
        XCTAssertTrue(archive.receive(record))
        XCTAssertTrue(archive.active.workouts.isEmpty)
        archive.ownership.select("A", at: start.addingTimeInterval(20))
        XCTAssertEqual(archive.active.workouts, [record])
        archive.removeActive()
        XCTAssertTrue(archive.receive(record))
        XCTAssertNil(archive.profiles["A"])
        XCTAssertTrue(archive.active.workouts.isEmpty)
    }
    func testExplicitMigrationAndReplay() throws {
        var archive = AccountArchive()
        let record = Workout(id: UUID(), startedAt: Date.now.addingTimeInterval(-60), duration: 20, count: 5, detected: 5, confidence: nil)
        XCTAssertTrue(archive.receive(record))
        archive.ownership.select("A")
        XCTAssertTrue(archive.active.workouts.isEmpty)
        archive.importGuest()
        archive = try JSONDecoder().decode(AccountArchive.self, from: JSONEncoder().encode(archive))
        XCTAssertTrue(archive.receive(record))
        XCTAssertEqual(archive.active.workouts.count, 1)
        archive.ownership.select("")
        XCTAssertTrue(archive.active.workouts.isEmpty)
    }
}
