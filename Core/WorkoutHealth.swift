import Foundation

/// A local, account-scoped choice shared only with the paired device. No choice means off,
/// even when an earlier version already has permission to run workout sessions.
struct HealthChoice: Codable, Equatable {
    let owner: String
    let enabled: Bool
    let changedAt: Date

    var packetData: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(self)
    }

    static func received(_ data: Data?, for activeOwner: String, replacing previous: HealthChoice?) -> HealthChoice? {
        guard let data, let choice = try? JSONDecoder().decode(Self.self, from: data),
              choice.supersedes(previous, for: activeOwner) else { return nil }
        return choice
    }

    private func supersedes(_ previous: HealthChoice?, for activeOwner: String) -> Bool {
        guard owner == activeOwner, !owner.isEmpty, owner != "deleted" else { return false }
        guard let previous else { return true }
        // A simultaneous opt-out wins. Replaying a setting doesn't start a new authorization flow.
        return changedAt > previous.changedAt || (changedAt == previous.changedAt && !enabled && previous.enabled)
    }

    func permitsWrite(for identity: Ownership.Change, current: HealthChoice?, authorized: Bool) -> Bool {
        enabled && owner == identity.owner && self == current && authorized
    }
}

/// A single monotonic clock drives the watch display, saved duration and HealthKit events.
/// Never persist system uptime or add review time to the wall-clock interval.
struct WorkoutTiming {
    let start: Date
    private let origin: TimeInterval
    private var pausedAt: TimeInterval?
    private(set) var pauses: [DateInterval] = []
    private(set) var end: Date?

    init(start: Date, uptime: TimeInterval) {
        self.start = start
        origin = uptime
    }

    func elapsed(at uptime: TimeInterval) -> TimeInterval {
        // Rest is part of the session. Only entering review stops the clock.
        end?.timeIntervalSince(start) ?? max(0, uptime - origin)
    }

    mutating func pause(at uptime: TimeInterval) {
        guard end == nil, pausedAt == nil else { return }
        pausedAt = uptime
    }

    mutating func resume(at uptime: TimeInterval) {
        guard end == nil, let pausedAt else { return }
        self.pausedAt = nil
        guard uptime > pausedAt else { return }
        pauses.append(DateInterval(start: start.addingTimeInterval(pausedAt - origin),
                                   end: start.addingTimeInterval(uptime - origin)))
    }

    mutating func finish(at uptime: TimeInterval) {
        guard end == nil else { return }
        // Close a trailing rest without resuming motion collection.
        resume(at: uptime)
        end = start.addingTimeInterval(elapsed(at: uptime))
    }
}

/// Absence means not requested. An unconfirmed attempt is only eligible for lookup, never replay.
enum HealthWrite: String, Codable {
    case unconfirmed, saved, failed

    static func syncIdentifier(_ id: UUID) -> String { "dundun.squat.\(id.uuidString)" }
    // A count of zero distinguishes an uninterrupted session from missing legacy metadata.
    static let pauseCountKey = "app.dundun.squats.pauseCountV1"
    static let restSegmentKey = "app.dundun.squats.restV1"
}

enum WatchSaveResult {
    case inserted, duplicate, failed
}
