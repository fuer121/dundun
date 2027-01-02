import Foundation

/// One builder's latest statistics, in beats per minute and cumulative active kcal.
/// Display only: neither these readings nor the result belong in the workout archive.
struct WatchWorkoutReadings: Equatable {
    let workoutID: UUID
    let heartRate: Double?
    let activeKilocalories: Double?
    let averageHeartRate: Double?

    init(workoutID: UUID, heartRate: Double? = nil, activeKilocalories: Double? = nil,
         averageHeartRate: Double? = nil) {
        self.workoutID = workoutID
        self.heartRate = heartRate.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.activeKilocalories = activeKilocalories.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        self.averageHeartRate = averageHeartRate.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    func forWorkout(_ id: UUID) -> Self? {
        workoutID == id ? self : nil
    }
}

/// Snapshot the confirmed record before resetting the session. The caller owns the local save gate.
struct WatchWorkoutResult: Identifiable {
    enum Kind { case completed, reachedGoal, extra }

    let id: UUID
    let owner: String
    let startedAt: Date
    let duration: TimeInterval
    let progress: DailyProgress
    let activeKilocalories: Double?
    let averageHeartRate: Double?

    init?(context: WorkoutContext, record: Workout, readings: WatchWorkoutReadings?) {
        guard record.id == context.id, record.startedAt == context.startedAt, record.isValid else { return nil }
        id = record.id
        owner = context.identity.owner
        startedAt = record.startedAt
        duration = record.duration
        progress = context.progress(current: record.count)
        let matched = readings?.forWorkout(record.id)
        activeKilocalories = matched?.activeKilocalories
        averageHeartRate = matched?.averageHeartRate
    }

    // A single save can cross the goal without ending on a set boundary.
    var kind: Kind {
        if progress.saved >= progress.goal.total { return .extra }
        return progress.goalReached ? .reachedGoal : .completed
    }
}
