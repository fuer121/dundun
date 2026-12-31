import Foundation

/// A single /sync request, rebuilt from the last durable snapshot on retry.
struct WorkoutBackup {
    struct Request: Encodable {
        let goal: Int
        let goalSets: Int
        let repsPerSet: Int
        let workouts: [Workout]
        let changed: Bool
        let syncVersion: Int?
        let cursor: String?
    }

    struct Response {
        enum History {
            case full([Workout])
            case page([Workout], confirmedIDs: [UUID], nextCursor: String?, hasMore: Bool)
        }
        var profile: MemberProfile?
        let goal: Int
        let goalSets: Int?
        let repsPerSet: Int?
        let history: History
    }

    enum Failure: Error { case expiredCursor, invalidResponse, storage }

    private static let batchSize = 500
    private let owner: String
    private let target: DailyGoal
    private let previousCursor: String?
    let request: Request

    init?(accounts: AccountArchive, owner: String, incremental: Bool = true) {
        guard owner == accounts.ownership.active, accounts.hasCompletedProfile else { return nil }
        self.owner = owner
        let local = accounts.active
        target = local.dailyGoal
        previousCursor = local.syncCursor
        var batch = [Workout]()
        for workout in local.workouts where !local.uploaded.contains(workout.id) {
            batch.append(workout)
            if batch.count == Self.batchSize { break }
        }
        request = Request(goal: target.total, goalSets: target.sets, repsPerSet: target.repsPerSet,
                          workouts: batch, changed: local.changed, syncVersion: incremental ? 2 : nil,
                          cursor: incremental ? previousCursor : nil)
    }

    private func isCurrent(_ accounts: AccountArchive) -> Bool {
        owner == accounts.ownership.active && accounts.hasCompletedProfile && accounts.active.syncCursor == previousCursor
    }

    /// Only a successful commit publishes the cursor for the next request. A nil snapshot means
    /// that the login changed (even if it was replaced by another session for the same account).
    @MainActor
    static func synchronize(owner: String, incremental: Bool = true, snapshot: () -> AccountArchive?,
                            send: (Request) async throws -> Response, commit: (AccountArchive) -> Bool) async throws {
        var usePages = incremental
        var didReset = false
        while let source = snapshot(), let step = WorkoutBackup(accounts: source, owner: owner, incremental: usePages) {
            let response: Response
            do {
                response = try await send(step.request)
            } catch Failure.expiredCursor {
                guard var current = snapshot(), step.isCurrent(current) else { return }
                guard !didReset, step.request.cursor != nil else { throw Failure.expiredCursor }
                current.active.syncCursor = nil
                guard commit(current) else { throw Failure.storage }
                didReset = true
                continue
            }
            guard let current = snapshot(), step.isCurrent(current) else { return }
            guard let next = step.applying(response, to: current) else { throw Failure.invalidResponse }
            if next.active != current.active, !commit(next) { throw Failure.storage }
            switch response.history {
            case .full: usePages = false
            case .page(_, _, _, let more) where more: continue
            default: break
            }
            // A short batch covered all pending uploads unless another delivery arrived in flight.
            if step.request.workouts.count < batchSize && source.active.workouts.count == current.active.workouts.count {
                return
            }
            if next.active.pendingBackupCount == 0 { return }
        }
    }

    /// Merge into the *current* account, including deliveries and edits made while the request was in flight.
    func applying(_ response: Response, to accounts: AccountArchive) -> AccountArchive? {
        guard isCurrent(accounts),
              let restored = DailyGoal.restore(total: response.goal, sets: response.goalSets,
                                               repsPerSet: response.repsPerSet) else { return nil }
        var profile = accounts.active
        if let member = response.profile {
            guard member.number == profile.member?.number, member.isComplete else { return nil }
            if member.revision > (profile.member?.revision ?? -1) { profile.member = member }
        }
        let records: [Workout]
        let sent = Set(request.workouts.map(\.id))
        switch response.history {
        case .full(let history):
            records = history
            profile.syncCursor = nil
        case .page(let changes, let ids, let next, let more):
            guard request.syncVersion == 2, changes.count <= Self.batchSize,
                  ids.count == sent.count, Set(ids) == sent else { return nil }
            if changes.isEmpty {
                guard !more, next == previousCursor else { return nil }
            } else {
                guard let next, !next.isEmpty, next != previousCursor else { return nil }
            }
            // The upload may be acknowledged pages before it appears in the download.
            records = changes
            profile.syncCursor = next
            profile.uploaded.formUnion(sent)
        }

        let review = Set(profile.awaitingReview?.map(\.id) ?? [])
        guard sent.isDisjoint(with: review) else { return nil }
        var incoming = [UUID: Workout]()
        for record in records {
            guard record.isValid else { return nil }
            if review.contains(record.id) { continue }
            guard incoming.updateValue(record, forKey: record.id) == nil else { return nil }
        }
        if case .full = response.history, !sent.isSubset(of: incoming.keys) { return nil }
        // Index the page, not the whole archive. An idle sync needs no history merge or sort.
        if !incoming.isEmpty {
            profile.uploaded.formUnion(incoming.keys)
            for local in profile.workouts {
                if let remote = incoming.removeValue(forKey: local.id), remote != local { return nil }
                if incoming.isEmpty { break }
            }
            if !incoming.isEmpty {
                profile.workouts += records.filter { incoming[$0.id] != nil }
                profile.workouts.sort { $0.startedAt > $1.startedAt }
            }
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

extension WorkoutBackup.Response: Decodable {
    private enum Key: CodingKey {
        case profile, goal, goalSets, repsPerSet, workouts, syncVersion, changes, confirmedIDs, nextCursor, hasMore
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Key.self)
        profile = try fields.decodeIfPresent(MemberProfile.self, forKey: .profile)
        goal = try fields.decode(Int.self, forKey: .goal)
        goalSets = try fields.decodeIfPresent(Int.self, forKey: .goalSets)
        repsPerSet = try fields.decodeIfPresent(Int.self, forKey: .repsPerSet)
        // Never mistake a truncated or mixed page for a successful legacy snapshot.
        if fields.contains(.workouts) {
            guard ![Key.syncVersion, .changes, .confirmedIDs, .nextCursor, .hasMore].contains(where: fields.contains)
            else { throw WorkoutBackup.Failure.invalidResponse }
            history = .full(try fields.decode([Workout].self, forKey: .workouts))
        } else {
            guard try fields.decode(Int.self, forKey: .syncVersion) == 2, profile != nil else {
                throw WorkoutBackup.Failure.invalidResponse
            }
            history = .page(try fields.decode([Workout].self, forKey: .changes),
                            confirmedIDs: try fields.decode([UUID].self, forKey: .confirmedIDs),
                            nextCursor: try fields.decode(String?.self, forKey: .nextCursor),
                            hasMore: try fields.decode(Bool.self, forKey: .hasMore))
        }
    }
}
