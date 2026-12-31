import Foundation

struct Workout: Codable, Equatable, Identifiable {
    let id: UUID
    let startedAt: Date
    let duration: TimeInterval
    let count: Int
    let detected: Int
    let confidence: Double?

    var isValid: Bool {
        startedAt.timeIntervalSince1970.isFinite && duration > 0 && duration <= 86_400
            && (1...99_999).contains(count) && (0...99_999).contains(detected)
            && (confidence.map { (0...1).contains($0) } ?? true)
    }
}

extension TimeInterval {
    var clockText: String {
        let seconds = Int(max(0, self))
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

/// Sets can span saved workouts. The goal is a milestone, not a limit.
struct DailyProgress: Equatable {
    enum Completion: Hashable {
        case set(Int)
        case dailyGoal
        case extraSet(Int)
    }

    let goal: DailyGoal
    let saved: Int
    var current: Int = 0

    var total: Int { saved + current }
    var completedSets: Int { total / goal.repsPerSet }
    var goalReached: Bool { total >= goal.total }

    var repsInSet: Int {
        let remainder = total % goal.repsPerSet
        return remainder == 0 && current > 0 ? goal.repsPerSet : remainder
    }

    /// Only the rep that finishes the set earns feedback, never a saved boundary on restart.
    var completion: Completion? {
        guard current > 0, total.isMultiple(of: goal.repsPerSet) else { return nil }
        if total == goal.total { return .dailyGoal }
        if goalReached { return .extraSet(completedSets - goal.sets) }
        return .set(completedSets)
    }
}

/// Only the confirmed count can change after a session starts. Settings received
/// while paused or reviewing apply to the next session.
struct WorkoutContext {
    let id: UUID
    let startedAt: Date
    let identity: Ownership.Change
    private let initial: DailyProgress

    init?(id: UUID = UUID(), startedAt: Date, ownership: Ownership, goal: DailyGoal,
          archive: WorkoutArchive, calendar: Calendar = .current) {
        guard let identity = ownership.changes.last, identity.start <= startedAt,
              !identity.owner.isEmpty, identity.owner != "deleted" else { return nil }
        self.id = id
        self.startedAt = startedAt
        self.identity = identity
        initial = archive.dailyProgress(on: startedAt, ownership: ownership, goal: goal, calendar: calendar)
    }

    func canReview(ownership: Ownership, canTrain: Bool) -> Bool {
        canTrain && ownership.active == identity.owner
    }

    func progress(current: Int) -> DailyProgress {
        DailyProgress(goal: initial.goal, saved: initial.saved, current: current)
    }

    func record(count: Int, detected: Int, confidence: Double?, duration: TimeInterval) -> Workout {
        Workout(id: id, startedAt: startedAt, duration: duration, count: count,
                detected: detected, confidence: confidence)
    }
}

struct TrainingHistory {
    let calendar: Calendar
    private let byDay: [Date: [Workout]]

    init(_ workouts: [Workout], calendar: Calendar = .autoupdatingCurrent) {
        self.calendar = calendar
        byDay = Dictionary(grouping: workouts) { calendar.startOfDay(for: $0.startedAt) }
    }

    func sessions(on day: Date) -> [Workout] {
        byDay[calendar.startOfDay(for: day)] ?? []
    }

    func days(inMonthOf day: Date) -> [Date?] {
        guard let month = calendar.dateInterval(of: .month, for: day),
              let range = calendar.range(of: .day, in: .month, for: day) else { return [] }
        let padding = (calendar.component(.weekday, from: month.start) + 5) % 7
        return Array(repeating: nil, count: padding) + range.map {
            calendar.date(byAdding: .day, value: $0 - 1, to: month.start)
        }
    }

    func week(around day: Date) -> [Date] {
        let offset = (calendar.component(.weekday, from: day) + 5) % 7
        return (0..<7).compactMap {
            calendar.date(byAdding: .day, value: $0 - offset, to: calendar.startOfDay(for: day))
        }
    }
}
