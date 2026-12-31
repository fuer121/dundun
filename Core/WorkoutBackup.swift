import Foundation

/// A single /sync request. Retries are rebuilt from the last durable account
/// snapshot, independently of whether a watch still needs its receipt.
struct WorkoutBackup {
    struct Payload: Codable {
        var profile: MemberProfile?
        let goal: Int
        let goalSets: Int?
        let repsPerSet: Int?
        let workouts: [Workout]
        var changed: Bool?
    }

    private let owner: String
    private let target: DailyGoal
    let request: Payload

    init?(accounts: AccountArchive, owner: String) {
        guard owner == accounts.ownership.active, accounts.hasCompletedProfile else { return nil }
        self.owner = owner
        let local = accounts.active
        target = local.dailyGoal
        let batch = local.workouts.lazy.filter { !local.uploaded.contains($0.id) }.prefix(500)
        request = Payload(goal: target.total, goalSets: target.sets, repsPerSet: target.repsPerSet,
                          workouts: Array(batch), changed: local.changed)
    }

    /// Merge into the current snapshot, preserving edits and deliveries made
    /// during the request. The caller commits data and confirmations together.
    func applying(_ response: Payload, to accounts: AccountArchive) -> AccountArchive? {
        guard owner == accounts.ownership.active, accounts.hasCompletedProfile,
              let restored = DailyGoal.restore(total: response.goal, sets: response.goalSets,
                                               repsPerSet: response.repsPerSet) else { return nil }
        var profile = accounts.active
        let review = Set(profile.awaitingReview?.map(\.id) ?? [])
        var indices = [UUID: Int]()
        for (index, workout) in profile.workouts.enumerated() { indices[workout.id] = index }
        var confirmed = Set<UUID>()
        let localCount = profile.workouts.count
        for record in response.workouts {
            guard record.isValid else { return nil }
            if review.contains(record.id) { continue }
            if let index = indices[record.id] {
                guard profile.workouts[index] == record else { return nil }
            } else {
                indices[record.id] = profile.workouts.count
                profile.workouts.append(record)
            }
            confirmed.insert(record.id)
        }
        // A partial or conflicting response must not clear pending records or
        // cause an immediate retry loop against the same unconfirmed batch.
        guard request.workouts.allSatisfy({ confirmed.contains($0.id) }) else { return nil }
        if profile.workouts.count > localCount { profile.workouts.sort { $0.startedAt > $1.startedAt } }
        profile.uploaded = confirmed
        if let member = response.profile, member.revision > (profile.member?.revision ?? -1) {
            profile.member = member
        }
        if profile.dailyGoal == target && profile.changed == request.changed {
            // Older servers echo only a total. Keep a custom split with that same total.
            if response.goalSets != nil || response.goal != target.total { profile.dailyGoal = restored }
            profile.changed = false
        }
        var next = accounts
        next.active = profile
        return next
    }
}
