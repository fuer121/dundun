import SwiftUI

struct WatchTrainingView<Celebration: View>: View {
    let context: WorkoutContext
    let count: Int
    let elapsed: TimeInterval
    let motionStatus: String
    let paused: Bool
    let day: String
    let readings: WatchWorkoutReadings?
    let togglePause: () -> Void
    let finish: () -> Void
    @ViewBuilder let celebration: () -> Celebration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let progress = context.progress(current: count)
        let metrics = readings?.forWorkout(context.id)
        VStack(spacing: Spacing.inline) {
            HStack {
                Text(elapsed.clockText).monospacedDigit().font(.caption.bold())
                Spacer(minLength: 4)
                Text(paused ? "计数已暂停" : motionStatus).font(.caption2)
                    .foregroundStyle(paused ? Color.volt : .muted)
            }
            .lineLimit(1).minimumScaleFactor(0.65)

            ResultNumber("\(progress.repsInSet) / \(progress.goal.repsPerSet)")
                .frame(maxWidth: .infinity, minHeight: 26, maxHeight: 58)
                .layoutPriority(-1)
                .transition(.opacity)
                .id(count)
                .animation(reduceMotion ? nil : .snappy, value: count)
                .accessibilityLabel("本组 \(progress.repsInSet) 次，共 \(progress.goal.repsPerSet) 次")
                .overlay { celebration() }

            HStack(spacing: 4) {
                MetricLabel(metric: .pulse, value: metrics?.heartRate)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MetricLabel(metric: .energy, value: metrics?.activeKilocalories)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.caption2.bold())

            Text("\(day) \(progress.total) / \(progress.goal.total) · \(progress.completedSets) / \(progress.goal.sets) 组")
                .font(.caption2).foregroundStyle(progress.goalReached ? Color.ink : .muted)
                .lineLimit(1).minimumScaleFactor(0.6)

            HStack(spacing: 8) {
                Button(action: togglePause) {
                    Image(systemName: paused ? "play.fill" : "pause.fill")
                }.buttonStyle(PillStyle(fill: .volt)).accessibilityLabel(paused ? "继续" : "暂停")
                Button(action: finish) {
                    Image(systemName: "stop.fill")
                }.buttonStyle(PillStyle()).accessibilityLabel("结束并核对")
            }
        }
        .foregroundStyle(Color.ink)
    }
}

private struct MetricLabel: View {
    enum Metric { case pulse, averagePulse, energy }
    let metric: Metric
    let value: Double?

    private var name: String {
        switch metric {
        case .pulse: "当前心率"
        case .averagePulse: "平均心率"
        case .energy: "本场活动能量"
        }
    }

    private var unit: String { metric == .energy ? "千卡" : "次/分" }

    private var number: String {
        guard let value else { return "—" }
        if metric == .energy, value > 0, value < 0.1 { return "<0.1" }
        return value.formatted(.number.grouping(.never).precision(.fractionLength(0...(metric == .energy ? 1 : 0))))
    }

    var body: some View {
        let suffix = value == nil ? "" : unit
        HStack(spacing: 2) {
            Image(systemName: metric == .energy ? "flame.fill" : "heart.fill")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.volt)
            Text("\(number)\(Text(suffix).foregroundStyle(Color.muted))")
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value == nil ? "\(name)暂无读数" : "\(name) \(number) \(unit)")
    }
}

struct WatchResultView: View {
    let result: WatchWorkoutResult
    let day: String
    let onReturn: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var heading: (symbol: String, title: String) {
        switch result.kind {
        case .completed: ("checkmark.circle.fill", "本场完成")
        case .reachedGoal: ("trophy.fill", "\(day)目标达成！")
        case .extra: ("bolt.fill", "本场加练")
        }
    }

    var body: some View {
        let progress = result.progress
        VStack(spacing: 5) {
            Label(heading.title, systemImage: heading.symbol)
                .font(.headline).foregroundStyle(Color.volt)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(String(progress.current)).font(.result(54))
                Text("次").font(.headline)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("本场 \(progress.current) 次")
            Text("\(day) \(progress.total) / \(progress.goal.total) 次").font(.caption.bold())
            HStack {
                Text("用时")
                Spacer(minLength: 4)
                Text(result.duration.clockText).monospacedDigit()
            }
            if let energy = result.activeKilocalories {
                HStack {
                    Text("活动能量")
                    Spacer(minLength: 4)
                    MetricLabel(metric: .energy, value: energy)
                }
            }
            if let heart = result.averageHeartRate {
                HStack {
                    Text("平均心率")
                    Spacer(minLength: 4)
                    MetricLabel(metric: .averagePulse, value: heart)
                }
            }
        }
        .foregroundStyle(Color.ink).font(.caption2)
        .lineLimit(1).minimumScaleFactor(0.6)
        .task(id: result.id) {
            do { try await Task.sleep(for: .seconds(voiceOver ? 10 : 3)) }
            catch { return }
            onReturn()
        }
    }
}
