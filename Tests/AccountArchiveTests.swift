import XCTest
@testable import SquatCore

final class AccountArchiveTests: XCTestCase {
    func testPhoneReceiptIsNotCloudBackupAndCountsAreAccountScoped() throws {
        let legacy = Data("""
        {"workouts":[{"id":"01234567-89AB-CDEF-0123-456789ABCDEF","startedAt":1234,"duration":30,"count":20,"detected":20}],
         "pending":["01234567-89AB-CDEF-0123-456789ABCDEF"]}
        """.utf8)
        var watch = try JSONDecoder().decode(WorkoutArchive.self, from: legacy)
        let workout = try XCTUnwrap(watch.workouts.first)
        var phone = AccountArchive()
        phone.ownership.select("A", at: workout.startedAt)
        XCTAssertEqual(watch.deliveryCounts(for: phone.ownership).pending, 1)
        XCTAssertEqual(phone.receive(workout), .recorded(owner: "A"))
        watch.pending.remove(workout.id)
        XCTAssertEqual(watch.deliveryCounts(for: phone.ownership).received, 1)
        XCTAssertEqual(phone.active.pendingBackupCount, 1)
        phone.ownership.select("B", at: workout.startedAt.addingTimeInterval(60))
        XCTAssertEqual(watch.deliveryCounts(for: phone.ownership).received, 0)
        XCTAssertEqual(phone.active.pendingBackupCount, 0)
        phone.ownership.select("A", at: workout.startedAt.addingTimeInterval(90))
        phone.active.uploaded.insert(workout.id)
        XCTAssertEqual(phone.active.pendingBackupCount, 0)
        XCTAssertEqual(phone.receive(workout), .duplicate)
        XCTAssertEqual(phone.active.pendingBackupCount, 0)
    }

    func testTwoOfflineSessionsSurviveRestartAndLostReceipts() throws {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var phone = AccountArchive()
        phone.ownership.select("A", at: start)
        let identity = try XCTUnwrap(phone.ownership.changes.last)
        let sessions = [0, 120].map { offset in
            Workout(id: UUID(), startedAt: start.addingTimeInterval(Double(offset)),
                    duration: 30, count: 10, detected: 9, confidence: nil)
        }
        let watch = WorkoutArchive(workouts: sessions, pending: Set(sessions.map(\.id)),
                                   identities: Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, identity) }))
        let restored = try JSONDecoder().decode(WorkoutArchive.self, from: JSONEncoder().encode(watch))
        XCTAssertEqual(restored.pending, watch.pending)
        XCTAssertEqual(restored.identities, watch.identities)
        for expected in [WorkoutReception.recorded(owner: "A"), .duplicate] {
            for workout in restored.workouts where restored.pending.contains(workout.id) {
                XCTAssertEqual(phone.receive(workout, identity: restored.identities?[workout.id]), expected)
            }
            phone = try JSONDecoder().decode(AccountArchive.self, from: JSONEncoder().encode(phone))
        }
        let saved = phone.active.workouts
        XCTAssertEqual(Set(saved.map(\.id)), watch.pending)
        XCTAssertEqual(saved.count, 2)
        let progress = DailyProgress(goal: phone.active.dailyGoal, saved: saved.reduce(0) { $0 + $1.count })
        XCTAssertEqual(progress.total, 20)
        XCTAssertEqual(progress.completedSets, 1)
        phone.removeActive()
        for workout in restored.workouts {
            XCTAssertEqual(phone.receive(workout, identity: identity), .deleted)
            XCTAssertEqual(phone.receive(workout), .deleted) // Old watch without identity.
        }
        XCTAssertNil(phone.profiles["A"])
        XCTAssertTrue(phone.active.workouts.isEmpty)
    }

    func testProfileGateRejectsEmptyAndLegacyGeneratedNames() throws {
        let legacy = Data(#"{"number":"123456789","nickname":"蹲友6789","revision":0}"#.utf8)
        var member = try JSONDecoder().decode(MemberProfile.self, from: legacy)
        XCTAssertNil(member.avatar)
        XCTAssertFalse(member.isComplete)
        for name in ["", " 　\n", "·-_", "不可\n换行", "昵称😀", String(repeating: "一", count: 17)] {
            member.nickname = name
            XCTAssertFalse(member.hasValidNickname, name)
        }
        member.nickname = "  晨练 · 7  "
        XCTAssertEqual(member.normalizedNickname, "晨练 · 7")
        XCTAssertTrue(member.hasValidNickname)
        let chosen = MemberProfile(number: member.number, nickname: "蹲友6789", revision: 1, avatar: "penguin")
        XCTAssertTrue(chosen.isComplete)
    }

    func testProfileGateAndAvatarAreIsolatedAcrossSignOutAndAccountSwitch() throws {
        var archive = AccountArchive()
        archive.ownership.select("A")
        XCTAssertFalse(archive.hasCompletedProfile)
        archive.active.member = MemberProfile(number: "123456789", nickname: "企鹅", revision: 1, avatar: "penguin")
        archive = try JSONDecoder().decode(AccountArchive.self, from: JSONEncoder().encode(archive))
        XCTAssertTrue(archive.hasCompletedProfile)
        archive.ownership.select("")
        XCTAssertFalse(archive.hasCompletedProfile)
        archive.ownership.select("B")
        XCTAssertFalse(archive.hasCompletedProfile)
        XCTAssertNil(archive.active.member)
        archive.ownership.select("A")
        XCTAssertEqual(archive.active.member?.avatar, "penguin")
        archive.removeActive()
        XCTAssertFalse(archive.hasCompletedProfile)
    }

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

    func testLegacyDisabledBackupPreservesAccountDataAndGuestIsolation() throws {
        let data = Data(#"{"workouts":[],"goal":85,"backup":false,"changed":false,"uploaded":[]}"#.utf8)
        var archive = AccountArchive()
        let guest = Workout(id: UUID(), startedAt: .now, duration: 30, count: 10, detected: 10, confidence: nil)
        XCTAssertEqual(archive.receive(guest), .recorded(owner: ""))
        archive.ownership.select("A")
        archive.active = try JSONDecoder().decode(TrainingProfile.self, from: data)
        archive.active.member = MemberProfile(number: "123456789", nickname: "企鹅", revision: 1)
        XCTAssertTrue(archive.active.workouts.isEmpty)
        archive.importGuest()
        XCTAssertEqual(archive.active.dailyGoal.total, 85)
        XCTAssertEqual(archive.active.workouts, [guest])
        XCTAssertTrue(archive.active.uploaded.isEmpty)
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
        XCTAssertEqual(archive.receive(record), .recorded(owner: "A"))
        XCTAssertTrue(archive.active.workouts.isEmpty)
        archive.ownership.select("A", at: start.addingTimeInterval(20))
        XCTAssertEqual(archive.active.workouts, [record])
        archive.removeActive()
        XCTAssertEqual(archive.receive(record), .deleted)
        XCTAssertNil(archive.profiles["A"])
        XCTAssertTrue(archive.active.workouts.isEmpty)
    }
    func testExplicitMigrationAndReplay() throws {
        var archive = AccountArchive()
        let record = Workout(id: UUID(), startedAt: Date.now.addingTimeInterval(-60), duration: 20, count: 5, detected: 5, confidence: nil)
        XCTAssertEqual(archive.receive(record), .recorded(owner: ""))
        archive.ownership.select("A")
        XCTAssertTrue(archive.active.workouts.isEmpty)
        archive.importGuest()
        archive = try JSONDecoder().decode(AccountArchive.self, from: JSONEncoder().encode(archive))
        XCTAssertEqual(archive.receive(record), .duplicate)
        XCTAssertEqual(archive.active.workouts.count, 1)
        archive.ownership.select("")
        XCTAssertTrue(archive.active.workouts.isEmpty)
    }
}
