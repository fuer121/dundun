import Foundation

/// The existing on-disk format shared by the watch and the phone.
struct WorkoutArchive: Codable {
    var workouts: [Workout] = []
    var pending: Set<UUID> = []
    var accounts: AccountArchive?
    // Watch-only metadata; older records still use the phone's timeline.
    var identities: [UUID: Ownership.Change]?
    // Only the watch archive contains this journal. Neither Workout nor its delivery carries it.
    var healthWrites: [UUID: HealthWrite]?
    // Watch only, including when Health is disabled. No entry for older workouts.
    private(set) var pauseIntervals: [UUID: [DateInterval]]?

    func pauses(for id: UUID, ownership: Ownership) -> [DateInterval]? {
        guard !ownership.active.isEmpty, ownership.active != "deleted",
              identities?[id]?.owner == ownership.active,
              let workout = workouts.first(where: { $0.id == id }),
              !needsReview(workout, ownership) else { return nil }
        return pauseIntervals?[id]
    }

    /// Only publish a new snapshot after the workout, identity and pending ID are durable together.
    func saveForDelivery(_ workout: Workout, identity: Ownership.Change, health: HealthWrite? = nil,
                         pauses: [DateInterval] = [], commit: (Self) -> Bool) -> WatchSaveResult {
        guard workout.isValid, !identity.owner.isEmpty, identity.owner != "deleted",
              identity.start <= workout.startedAt else { return .failed }
        if let existing = workouts.first(where: { $0.id == workout.id }) {
            return existing == workout && identities?[workout.id] == identity ? .duplicate : .failed
        }
        var next = self
        if next.identities == nil { next.identities = [:] }
        next.identities?[workout.id] = identity
        if next.pauseIntervals == nil { next.pauseIntervals = [:] }
        next.pauseIntervals?[workout.id] = pauses
        next.workouts.append(workout)
        next.workouts.sort { $0.startedAt > $1.startedAt }
        next.pending.insert(workout.id)
        if let health {
            if next.healthWrites == nil { next.healthWrites = [:] }
            next.healthWrites?[workout.id] = health
        }
        return commit(next) ? .inserted : .failed
    }

    func healthIDs(_ state: HealthWrite, owner: String) -> Set<UUID> {
        guard let healthWrites, !owner.isEmpty else { return [] }
        return Set(healthWrites.compactMap { id, value in
            value == state && identities?[id]?.owner == owner ? id : nil
        })
    }

    /// Merge into the latest snapshot: a phone receipt or another save may have arrived meanwhile.
    func resolveHealth(_ ids: Set<UUID>, as outcome: HealthWrite, commit: (Self) -> Bool) -> Bool {
        let unresolved = ids.filter { healthWrites?[$0] == .unconfirmed }
        guard !unresolved.isEmpty, outcome != .unconfirmed else { return true }
        var next = self
        for id in unresolved { next.healthWrites?[id] = outcome }
        return commit(next)
    }

    @discardableResult
    func acknowledge(_ id: UUID, commit: (Self) -> Bool) -> Bool {
        guard pending.contains(id) else { return true }
        var next = self
        next.pending.remove(id)
        return commit(next)
    }

    private func belongsToActiveAccount(_ workout: Workout, _ ownership: Ownership) -> Bool {
        if let identity = identities?[workout.id] { return identity.owner == ownership.active }
        return ownership.owner(at: workout.startedAt) == ownership.active
    }

    private func needsReview(_ workout: Workout, _ ownership: Ownership) -> Bool {
        guard let identity = identities?[workout.id] else { return false }
        return identity.owner != ownership.owner(at: workout.startedAt)
            && ownership.confirmedOffline?.contains(workout.id) != true
    }

    func deliveryCounts(for ownership: Ownership) -> (pending: Int, received: Int, review: Int) {
        var counts = (pending: 0, received: 0, review: 0)
        guard !ownership.active.isEmpty, ownership.active != "deleted" else { return counts }
        for workout in workouts where belongsToActiveAccount(workout, ownership) {
            if pending.contains(workout.id) { counts.pending += 1 }
            else {
                counts.received += 1
                if needsReview(workout, ownership) { counts.review += 1 }
            }
        }
        return counts
    }

    func dailyProgress(on date: Date, ownership: Ownership, goal: DailyGoal,
                       calendar: Calendar = .current) -> DailyProgress {
        let day = calendar.dateInterval(of: .day, for: date)
        let saved = workouts.reduce(0) { sum, workout in
            guard let day, workout.startedAt >= day.start, workout.startedAt < day.end,
                  belongsToActiveAccount(workout, ownership), !needsReview(workout, ownership) else { return sum }
            return sum + workout.count
        }
        return DailyProgress(goal: goal, saved: saved)
    }
}

struct MemberProfile: Codable, Equatable {
    let number: String
    var nickname: String
    let revision: Int
    // Archives written before avatar support omitted this field.
    var avatar: String?

    var normalizedNickname: String {
        nickname.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }

    var hasValidNickname: Bool {
        let value = normalizedNickname
        return value.range(of: #"^[\p{L}\p{N} _·-]{1,16}$"#, options: .regularExpression) != nil &&
            value.range(of: #"[\p{L}\p{N}]"#, options: .regularExpression) != nil
    }

    var isComplete: Bool {
        // Earlier servers assigned an automatic name before the first edit.
        hasValidNickname && !(revision == 0 && normalizedNickname == "蹲友" + number.suffix(4))
    }
}

struct DailyGoal: Equatable {
    static let setRange = 1...20
    static let repRange = 1...100
    static let standard = DailyGoal(sets: 3, repsPerSet: 20)

    var sets: Int
    var repsPerSet: Int
    var total: Int { sets * repsPerSet }

    static func validated(sets: Int, repsPerSet: Int) -> DailyGoal? {
        guard setRange.contains(sets), repRange.contains(repsPerSet) else { return nil }
        return DailyGoal(sets: sets, repsPerSet: repsPerSet)
    }

    static func restore(total: Int, sets: Int?, repsPerSet: Int?) -> DailyGoal? {
        if sets == nil, repsPerSet == nil { return legacy(total: total) }
        guard let sets, let repsPerSet, let goal = validated(sets: sets, repsPerSet: repsPerSet),
              goal.total == total else { return nil }
        return goal
    }

    // Legacy goals were multiples of five. Keep the exact total and favor sets close to 20 reps.
    fileprivate static func legacy(total: Int) -> DailyGoal? {
        guard (5...500).contains(total), total.isMultiple(of: 5) else { return nil }
        let divisors = setRange.filter { total.isMultiple(of: $0) && repRange.contains(total / $0) }
        guard let count = divisors.min(by: { abs(total / $0 - 20) < abs(total / $1 - 20) }) else { return nil }
        return DailyGoal(sets: count, repsPerSet: total / count)
    }
}

struct TrainingProfile: Codable, Equatable {
    var member: MemberProfile?
    var workouts: [Workout] = []
    // Only on the phone, never in history or a sync batch until explicitly confirmed.
    var awaitingReview: [Workout]?
    var confirmedOffline: Set<UUID>?
    private(set) var goal = DailyGoal.standard.total
    private(set) var goalSets: Int?
    private(set) var repsPerSet: Int?
    var changed = false
    var uploaded: Set<UUID> = []
    // Absent in older archives. A page position belongs to this account, not to a login or device pair.
    var syncCursor: String?

    var pendingBackupCount: Int {
        workouts.reduce(0) { $0 + (uploaded.contains($1.id) ? 0 : 1) }
    }

    var dailyGoal: DailyGoal {
        get {
            DailyGoal.restore(total: goal, sets: goalSets, repsPerSet: repsPerSet)
                ?? DailyGoal.legacy(total: goal)
                ?? .standard
        }
        set {
            goal = newValue.total
            goalSets = newValue.sets
            repsPerSet = newValue.repsPerSet
        }
    }

    mutating func merge(_ records: [Workout]) {
        var known = Set(workouts.map(\.id))
        workouts += records.filter { $0.isValid && known.insert($0.id).inserted }
        workouts.sort { $0.startedAt > $1.startedAt }
    }
}

struct Ownership: Codable, Equatable {
    struct Change: Codable, Equatable {
        let start: Date
        var owner: String
    }
    var changes: [Change] = []
    // Only the active account's exceptions are included in the paired watch's timeline.
    var confirmedOffline: Set<UUID>?
    var active: String { changes.last?.owner ?? "" }
    func owner(at date: Date) -> String { changes.last { $0.start <= date }?.owner ?? "" }
    mutating func select(_ id: String, at date: Date = .now) {
        if active != id { changes.append(Change(start: date, owner: id)) }
    }
}

/// Both values must come from the same settings update. Never apply a new
/// account's goal to the previous account if one half of a message is invalid.
struct WatchSettings {
    let ownership: Ownership
    let goal: DailyGoal
    let canTrain: Bool

    init?(ownership data: Data, sets: Int?, repsPerSet: Int?, canTrain: Bool?) {
        guard let timeline = try? JSONDecoder().decode(Ownership.self, from: data),
              let sets, let repsPerSet,
              let target = DailyGoal.validated(sets: sets, repsPerSet: repsPerSet) else { return nil }
        ownership = timeline
        goal = target
        self.canTrain = canTrain == true && !timeline.active.isEmpty && timeline.active != "deleted"
    }
}

struct AccountArchive: Codable {
    var ownership = Ownership()
    var profiles: [String: TrainingProfile] = [:]
    var active: TrainingProfile {
        get { profiles[ownership.active] ?? TrainingProfile() }
        set { profiles[ownership.active] = newValue }
    }

    var hasCompletedProfile: Bool {
        !ownership.active.isEmpty && active.member?.isComplete == true
    }

    var watchOwnership: Ownership {
        var timeline = ownership
        timeline.confirmedOffline = active.confirmedOffline
        return timeline
    }

    mutating func importGuest() {
        guard !ownership.active.isEmpty, let guest = profiles[""] else { return }
        active.merge(guest.workouts)
        if active.member == nil && !active.changed && active.uploaded.isEmpty {
            active.dailyGoal = guest.dailyGoal
        }
        profiles[""] = TrainingProfile()
        // Late deliveries from the same guest periods belong to this account too.
        if ownership.changes.first?.start != .distantPast {
            ownership.changes.insert(.init(start: .distantPast, owner: ""), at: 0)
        }
        for i in ownership.changes.indices where ownership.changes[i].owner.isEmpty {
            ownership.changes[i].owner = ownership.active
        }
    }

    mutating func removeActive() {
        let id = ownership.active
        guard !id.isEmpty else { return }
        profiles[id] = nil
        for i in ownership.changes.indices where ownership.changes[i].owner == id {
            ownership.changes[i].owner = "deleted"
        }
        ownership.select("")
    }

    mutating func receive(_ workout: Workout, identity: Ownership.Change? = nil) -> WorkoutReception {
        guard workout.isValid else { return .invalid }
        let id = ownership.owner(at: workout.startedAt)
        if let identity {
            guard !identity.owner.isEmpty, identity.owner != "deleted", identity.start <= workout.startedAt else { return .invalid }
            // Deletion replaces the original login interval even when the watch
            // started offline after another account had already signed in.
            if ownership.changes.contains(.init(start: identity.start, owner: "deleted")) { return .deleted }
        } else if id == "deleted" {
            return .deleted
        }
        for (owner, profile) in profiles {
            if let existing = profile.workouts.first(where: { $0.id == workout.id })
                ?? profile.awaitingReview?.first(where: { $0.id == workout.id }) {
                return existing == workout && owner == (identity?.owner ?? id) ? .duplicate : .conflict
            }
        }
        if let identity, identity.owner != id {
            // Never create a guest record or credit the new account on disagreement.
            // With no local profile, keep the watch copy pending until sign-in.
            guard var profile = profiles[identity.owner] else { return .missingProfile }
            profile.awaitingReview = (profile.awaitingReview ?? []) + [workout]
            profiles[identity.owner] = profile
            return .awaitingReview
        }
        profiles[id, default: TrainingProfile()].merge([workout])
        return .recorded(owner: id)
    }

    mutating func confirmWorkout(_ id: UUID) -> Bool {
        guard hasCompletedProfile, var review = active.awaitingReview,
              let index = review.firstIndex(where: { $0.id == id }) else { return false }
        active.merge([review.remove(at: index)])
        active.confirmedOffline = (active.confirmedOffline ?? []).union([id])
        active.awaitingReview = review.isEmpty ? nil : review
        return true
    }
}
