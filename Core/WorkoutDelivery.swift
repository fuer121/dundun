import Foundation

enum WorkoutReception: Equatable {
    case recorded(owner: String), awaitingReview, duplicate, deleted
    case conflict, invalid, missingProfile, writeFailed

    var shouldAcknowledge: Bool {
        switch self {
        case .recorded, .awaitingReview, .duplicate, .deleted: true
        case .conflict, .invalid, .missingProfile, .writeFailed: false
        }
    }

    func shouldStartBackup(for activeOwner: String) -> Bool {
        self == .recorded(owner: activeOwner) && !activeOwner.isEmpty
    }
}

/// The legacy payload has no identity. A malformed identity must not silently
/// downgrade a new watch to the legacy timeline-only rules.
struct WorkoutDelivery {
    let workout: Workout
    let identity: Ownership.Change?

    init(_ workout: Workout, identity: Ownership.Change?) {
        self.workout = workout
        self.identity = identity
    }

    init?(packet: [String: Any]) {
        guard let key = packet["id"] as? String, let id = UUID(uuidString: key),
              let data = packet["workout"] as? Data,
              let workout = try? JSONDecoder().decode(Workout.self, from: data),
              workout.id == id else { return nil }
        self.workout = workout
        if let raw = packet["identity"] {
            guard let data = raw as? Data,
                  let decoded = try? JSONDecoder().decode(Ownership.Change.self, from: data) else { return nil }
            identity = decoded
        } else {
            identity = nil
        }
    }

    func packet() throws -> [String: Any] {
        var packet: [String: Any] = ["id": workout.id.uuidString, "workout": try JSONEncoder().encode(workout)]
        if let identity { packet["identity"] = try JSONEncoder().encode(identity) }
        return packet
    }

    /// Only the durable outcome may drive a receipt or start a cloud backup.
    func deliver(to accounts: AccountArchive, commit: (AccountArchive) -> Bool) -> WorkoutReception {
        var next = accounts
        let result = next.receive(workout, identity: identity)
        switch result {
        case .recorded, .awaitingReview: return commit(next) ? result : .writeFailed
        default: return result
        }
    }
}
