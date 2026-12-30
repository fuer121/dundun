import SwiftUI

enum Period: String, CaseIterable {
    case day = "今日", week = "本周", month = "本月"

    func start(on day: Date, calendar: Calendar) -> Date {
        switch self {
        case .day: calendar.startOfDay(for: day)
        case .week: TrainingHistory([], calendar: calendar).week(around: day).first ?? day
        case .month: calendar.dateInterval(of: .month, for: day)?.start ?? day
        }
    }
}

struct DailySummary: View {
    let workouts: [Workout]
    let today: Date
    @Binding var period: Period
    @Binding var detail: Workout?
    let editGoal: () -> Void
    let guide: () -> Void
    let openDay: (Date) -> Void
    @EnvironmentObject private var store: WorkoutStore
    @State private var review: Workout?
    private let calendar = Calendar.autoupdatingCurrent

    var body: some View {
        let start = period.start(on: today, calendar: calendar)
        let end = calendar.dateInterval(of: .day, for: today)?.end ?? today
        let sessions = workouts.filter { $0.startedAt >= start && $0.startedAt < end }
        let days = Dictionary(grouping: sessions) { calendar.startOfDay(for: $0.startedAt) }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                poster(sessions, days: days.count)
                if let pending = store.accounts.active.awaitingReview, !pending.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Subhead(title: "待核对的训练", code: "WATCH")
                        Note("开练时手表和手机上的账户不一致。请只认领自己的训练，核对前不会计入成绩或备份。")
                        ForEach(pending) { workout in
                            Button { review = workout } label: {
                                MenuRow(title: workout.startedAt.formatted(date: .abbreviated, time: .shortened),
                                        value: "\(workout.count) 次 · 核对")
                            }
                        }
                    }.padding(.horizontal, Spacing.page)
                }
                if sessions.isEmpty {
                    if store.accounts.active.awaitingReview?.isEmpty != false {
                        emptyState.padding(.top, 20)
                    }
                } else if period == .day {
                    SessionRows(sessions: sessions, detail: $detail).padding(.horizontal, 20)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(days.keys.sorted(by: >).enumerated()), id: \.element) { i, date in
                            let records = days[date] ?? []
                            Button { openDay(date) } label: {
                                RecordRow(rank: i + 1, title: date.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month().day()),
                                          subtitle: "\(records.count) 场 · \(records.reduce(0) { $0 + $1.duration }.clockText)",
                                          count: records.reduce(0) { $0 + $1.count })
                            }
                        }
                    }.padding(.horizontal, 20)
                }
            }.padding(.bottom, 24)
        }.scrollIndicators(.hidden).sensoryFeedback(.selection, trigger: period)
            .confirmationDialog("将这场训练计入当前账户并自动备份？", isPresented: Binding(
                get: { review != nil }, set: { if !$0 { review = nil } }
            ), titleVisibility: .visible, presenting: review) { workout in
                Button("确认是我的训练") { store.confirmWorkout(workout.id) }
                Button("暂不认领", role: .cancel) {}
            } message: { workout in
                Text("\(workout.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(workout.count) 次 · \(workout.duration.clockText)")
            }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                let parts = calendar.dateComponents([.year, .month, .day], from: today)
                CodeLabel(String(format: "%04d.%02d.%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0))
                Spacer(minLength: 0)
                Button(action: guide) {
                    HStack(spacing: 4) {
                        Image(systemName: "applewatch").font(.system(size: 15))
                        Text(store.status.rawValue).font(.caption.weight(.medium))
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityHint("查看手表指南")
            }.foregroundStyle(Color.muted)
            PageTitle("深蹲记录")
            HStack(spacing: 24) {
                ForEach(Period.allCases, id: \.self) { item in
                    Button { period = item } label: { Text(item.rawValue).textTab(active: period == item) }
                }
                Spacer(minLength: 0)
            }
        }.padding(.horizontal, Spacing.page)
    }

    private func poster(_ sessions: [Workout], days: Int) -> some View {
        let total = sessions.reduce(0) { $0 + $1.count }
        let duration = sessions.reduce(0) { $0 + $1.duration }
        let goal = store.dailyGoal
        let progress = DailyProgress(goal: goal, saved: total)
        let summary = period == .day ? "\(sessions.count) 场 · \(progress.completedSets) / \(goal.sets) 组" : "\(sessions.count) 场"
        let difference = total - goal.total
        let status = difference == 0 ? "今日目标完成" : difference > 0 ? "超出目标 \(difference) 次" : "还差 \(-difference) 次"
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                CodeLabel("SQUATS / REPS")
                Spacer()
                Text("\(period.rawValue)总次数").font(.caption.bold())
            }
            ResultNumber(String(format: "%03ld", total))
                .accessibilityLabel("\(total) 次")
            HStack(spacing: 12) {
                RepGrid(count: total, scale: period == .day ? goal.total : max(total, 1), onPaper: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary).font(.headline)
                    Text("\(period == .day ? status : "训练 \(days) 天") · \(duration.clockText)").font(.footnote)
                }
                Spacer(minLength: 0)
                Button(action: editGoal) {
                    VStack(alignment: .trailing, spacing: 3) {
                        HStack(spacing: 4) {
                            Text("每日目标")
                            Image(systemName: "pencil")
                        }.font(.caption.bold())
                        Text("\(goal.sets) 组 × \(goal.repsPerSet) 次").font(.subheadline.bold())
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityLabel("调整每日目标，\(goal.sets) 组，每组 \(goal.repsPerSet) 次")
            }.lineLimit(1).minimumScaleFactor(0.68)
        }
        .padding(Spacing.page).foregroundStyle(Color.canvas).background(Color.volt)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Subhead(title: "从手表开始第一场训练", code: "WATCH")
            Note(store.status.installed ? "打开手表上的「蹲蹲」，完成校准后开始训练。保存后，记录会同步到这里。" : "在配对的 Apple Watch 上安装「蹲蹲」，做 3 次校准，就能开始计数。")
            Button(store.status.installed ? "查看计数指南" : "查看安装指南", action: guide)
                .buttonStyle(PillStyle()).padding(.top, 8)
        }.padding(.horizontal, 20)
    }
}

struct SessionRows: View {
    let sessions: [Workout]
    @Binding var detail: Workout?
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(sessions.enumerated()), id: \.element.id) { index, workout in
                Button { detail = workout } label: {
                    RecordRow(rank: index + 1,
                              title: workout.startedAt.formatted(.dateTime.locale(Locale(identifier: "en_GB")).hour().minute()),
                              subtitle: "用时 \(workout.duration.clockText)" + (workout.count == workout.detected ? "" : " · 已调整"),
                              count: workout.count)
                }.accessibilityHint("查看训练详情")
            }
        }
    }
}

private struct RecordRow: View {
    let rank: Int
    let title: String
    let subtitle: String
    let count: Int
    @EnvironmentObject private var store: WorkoutStore
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(String(format: "%02ld", rank)).font(.result(26)).foregroundStyle(Color.captionInk).fixedSize()
                RepGrid(count: count, scale: store.dailyGoal.repsPerSet)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
                Text(String(count)).font(.result(30)).accessibilityLabel("\(count) 次")
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.captionInk)
            }.lineLimit(1).minimumScaleFactor(0.65).frame(minHeight: 66).contentShape(Rectangle())
            Rule()
        }
    }
}

/// A square plate of 16 marks; a full plate means the current target was met.
private struct RepGrid: View {
    let count: Int
    let scale: Int
    var onPaper = false
    var body: some View {
        Canvas { context, size in
            let step = (size.width + 2) / 4
            let lit = count >= scale ? 16 : max(count > 0 ? 1 : 0, count * 16 / max(scale, 1))
            for i in 0..<16 {
                let rect = CGRect(x: CGFloat(i % 4) * step, y: CGFloat(3 - i / 4) * step, width: step - 2, height: step - 2)
                let color: Color = onPaper ? .black : .white
                if i < lit { context.fill(Path(rect), with: .color(color)) }
                else { context.stroke(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(onPaper ? .black : .captionInk), lineWidth: 1) }
            }
        }.frame(width: 48, height: 48).accessibilityHidden(true)
    }
}
