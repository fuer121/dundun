#if DEBUG
import SwiftUI

enum WatchWorkoutSamples {
    static func session(saved: Int = 0, goal: DailyGoal = .standard) -> WorkoutContext {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var ownership = Ownership()
        ownership.select("preview", at: start.addingTimeInterval(-300))
        let earlier = Workout(id: UUID(), startedAt: start.addingTimeInterval(-200), duration: 150,
                              count: saved, detected: saved, confidence: nil)
        return WorkoutContext(startedAt: start, ownership: ownership, goal: goal,
                              archive: WorkoutArchive(workouts: saved > 0 ? [earlier] : []))!
    }

    static func result(saved: Int, confirmed: Int, detected: Int? = nil, duration: TimeInterval = 72,
                       energy: Double? = 6.4, average: Double? = 117) -> WatchWorkoutResult {
        let context = session(saved: saved)
        let record = context.record(count: confirmed, detected: detected ?? confirmed, confidence: nil, duration: duration)
        let readings = WatchWorkoutReadings(workoutID: context.id, heartRate: 128,
                                            activeKilocalories: energy, averageHeartRate: average)
        return WatchWorkoutResult(context: context, record: record, readings: readings)!
    }
}

struct WatchTrainingPreview: View {
    private let context: WorkoutContext
    let count: Int
    let elapsed: TimeInterval
    private let heart: Double?
    private let energy: Double?
    private let playback: Bool
    @State private var seconds = 0
    @State private var moving = 0
    @State private var paused: Bool
    @State private var reviewing = false

    init(saved: Int = 0, count: Int = 12, elapsed: TimeInterval = 46, heart: Double? = 128,
         energy: Double? = 6.4, paused: Bool = false, goal: DailyGoal = .standard, playback: Bool = false) {
        context = WatchWorkoutSamples.session(saved: saved, goal: goal)
        self.count = count
        self.elapsed = elapsed
        self.heart = heart
        self.energy = energy
        self.playback = playback
        _paused = State(initialValue: paused)
    }

    var body: some View {
        let count = count + moving / 3
        let elapsed = elapsed + Double(seconds)
        let readings = WatchWorkoutReadings(workoutID: context.id, heartRate: heart,
                                            activeKilocalories: energy.map { $0 + Double(moving) / 10 })
        if reviewing {
            Text("核对本场 \(count) 次 · \(elapsed.clockText)")
        } else {
            WatchTrainingView(context: context, count: count, elapsed: elapsed, motionStatus: "可以下蹲",
                              paused: paused, day: "今日", readings: readings,
                              togglePause: { paused.toggle() }, finish: { reviewing = true }) { EmptyView() }
                .padding(.horizontal, 6)
                .task {
                    guard playback else { return }
                    while seconds < 30 {
                        do { try await Task.sleep(for: .seconds(1)) }
                        catch { return }
                        seconds += 1
                        if !paused { moving += 1 }
                    }
                }
        }
    }
}

struct WatchResultPreview: View {
    let result: WatchWorkoutResult
    var autoReturn = false
    @State private var returned = false

    var body: some View {
        if returned {
            Button("再看一次") { returned = false }
        } else {
            WatchResultView(result: result, day: "今日") { returned = autoReturn }
                .padding(.horizontal, 6)
        }
    }
}

#Preview("训练 · 暂停和继续") { WatchTrainingPreview() }
#Preview("跨场凑组 · 新场无读数") { WatchTrainingPreview(saved: 10, count: 0, elapsed: 0, heart: nil, energy: nil) }
#Preview("跨场凑组 · 仅心率") { WatchTrainingPreview(saved: 10, count: 10, energy: nil) }
#Preview("本场首组完成") { WatchTrainingPreview(count: 20, elapsed: 60, energy: 7.6) }
#Preview("换组 · 仅活动千卡") { WatchTrainingPreview(count: 21, elapsed: 63, heart: nil, energy: 7.9) }
#Preview("已暂停 · 长时大字") {
    WatchTrainingPreview(count: 100, elapsed: 39_608, heart: 136, energy: 1032.5, paused: true,
                         goal: DailyGoal(sets: 20, repsPerSet: 100)).dynamicTypeSize(.xxxLarge)
}
#Preview("普通完成 · 0+20") { WatchResultPreview(result: WatchWorkoutSamples.result(saved: 0, confirmed: 20)) }
#Preview("核对 20 改 19 · 40+19") {
    WatchResultPreview(result: WatchWorkoutSamples.result(saved: 40, confirmed: 19, detected: 20, energy: nil))
}
#Preview("刚好达标 · 40+20") { WatchResultPreview(result: WatchWorkoutSamples.result(saved: 40, confirmed: 20)) }
#Preview("越过目标 · 40+25 · 大字") {
    WatchResultPreview(result: WatchWorkoutSamples.result(saved: 40, confirmed: 25)).dynamicTypeSize(.xxxLarge)
}
#Preview("加练 · 60+10") {
    WatchResultPreview(result: WatchWorkoutSamples.result(saved: 60, confirmed: 10, average: nil))
}
#Preview("短场 · 无读数") {
    WatchResultPreview(result: WatchWorkoutSamples.result(saved: 0, confirmed: 1, duration: 2, energy: nil, average: nil))
}
#Preview("达标 · 自动返回") {
    WatchResultPreview(result: WatchWorkoutSamples.result(saved: 40, confirmed: 20), autoReturn: true)
}
#Preview("连续换组 · 暂停继续 · 30 秒回放") {
    WatchTrainingPreview(count: 19, elapsed: 57, energy: 7.3, playback: true)
}
#endif
