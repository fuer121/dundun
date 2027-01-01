import Foundation

/// A single, already matched training session. Never archived or sent with Workout.
struct SessionReadings {
    struct Pulse {
        let time: Date
        let bpm: Double
    }

    private let owner: String
    private let workoutID: UUID
    let activeKilocalories: Double?
    let elapsed: TimeInterval
    let pauses: [Range<TimeInterval>]
    let segments: [[Pulse]]
    let average: Double?
    let peak: Double?

    /// A drawing rule, not a claim about the watch's sampling frequency.
    private static let maximumGap: TimeInterval = 10

    static func canDrawLine(_ run: [Pulse]) -> Bool { run.count >= 3 }

    init(workout: Workout, owner: String, activeKilocalories: Double?, endedAt: Date?,
         pauses: [DateInterval], pulses: [Pulse]) {
        self.owner = owner
        workoutID = workout.id
        self.activeKilocalories = activeKilocalories.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let start = workout.startedAt
        // duration is active time. The plot also needs the actual gaps between training intervals.
        let end = max(start, endedAt ?? start)
        elapsed = end.timeIntervalSince(start)
        let breaks = pauses.map { ($0.start..<$0.end).clamped(to: start..<end) }.filter { !$0.isEmpty }
            .sorted { $0.lowerBound < $1.lowerBound }
        self.pauses = breaks.map { $0.lowerBound.timeIntervalSince(start)..<$0.upperBound.timeIntervalSince(start) }

        var runs: [[Pulse]] = []
        var total = 0.0
        var highest = 0.0
        var count = 0
        var pauseIndex = 0
        for pulse in pulses.sorted(by: { $0.time < $1.time }) {
            guard pulse.time >= start, pulse.time < end, pulse.bpm.isFinite, pulse.bpm > 0 else { continue }
            while pauseIndex < breaks.count, breaks[pauseIndex].upperBound <= pulse.time { pauseIndex += 1 }
            if pauseIndex < breaks.count, breaks[pauseIndex].contains(pulse.time) { continue }
            if let last = runs.last?.last, pulse.time.timeIntervalSince(last.time) <= Self.maximumGap,
               pauseIndex == 0 || last.time >= breaks[pauseIndex - 1].upperBound {
                runs[runs.count - 1].append(pulse)
            } else {
                runs.append([pulse])
            }
            total += pulse.bpm
            highest = max(highest, pulse.bpm)
            count += 1
        }
        segments = runs
        // Isolated readings are useful, but shouldn't suggest a representative trend.
        let hasTrend = runs.contains(where: Self.canDrawLine)
        average = hasTrend ? total / Double(count) : nil
        peak = hasTrend ? highest : nil
    }

    func matches(_ workout: Workout, activeOwner: String) -> Bool {
        !owner.isEmpty && owner != "deleted" && owner == activeOwner && workoutID == workout.id
    }
}
