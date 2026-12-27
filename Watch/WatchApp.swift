import SwiftUI

@main
struct WatchApp: App {
    @StateObject private var store = WorkoutStore()
    @StateObject private var controller = WorkoutController()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            WatchHome(session: controller, store: store)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .onChange(of: phase) { _, phase in
                    if phase == .active {
                        controller.refreshProfile()
                        store.refresh()
                    }
                }
        }
        .backgroundTask(.watchConnectivity) { await store.handleBackgroundDelivery() }
    }
}

private struct WatchHome: View {
    @ObservedObject var session: WorkoutController
    @ObservedObject var store: WorkoutStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let accent = Color.volt
    @State private var instructions = false
    @State private var confirmDiscard = false

    var body: some View {
        Group {
            switch session.stage {
            case .home: home
            case .preparing:
                VStack(spacing: 12) {
                    ProgressView("准备中…")
                    Button("取消", action: session.discard)
                }
            case .calibration: calibration
            case .calibrated:
                ScrollView {
                    VStack(spacing: 12) {
                        todayScore
                        VStack(spacing: 8) {
                            Text("校准完成 · 3/3").font(.headline)
                            primary("开始深蹲", action: session.start)
                            if let reason = session.lastIssue {
                                Text("上次未计入的提示").font(.caption2).foregroundStyle(Color.muted)
                                Text(reason).font(.footnote)
                            }
                            Button("稍后再练", action: session.discard)
                        }
                    }
                }
            case .training, .paused: training
            case .review: review
            }
        }
        .padding(.horizontal, 6)
        .buttonStyle(.plain)
        .foregroundStyle(Color.ink)
        .background(Color.canvas.ignoresSafeArea())
        .multilineTextAlignment(.center)
        .animation(reduceMotion ? nil : .snappy, value: session.stage)
        .sheet(isPresented: $instructions) {
            ScrollView {
                VStack(spacing: 8) {
                    Text("校准 3 次").font(.heading(21))
                    Text("每次记录后手表会轻触提醒。校准不计入训练。")
                    Text("双脚约与肩同宽，双手贴近胸前，等到显示「可以下蹲」再开始。")
                    Text("臀部向后坐，膝盖朝向脚尖。保持脚跟着地，起身站稳再继续。")
                    Text("手表学习手腕轨迹，无法判断膝盖和背部姿势。")
                        .font(.footnote).foregroundStyle(Color.muted)
                    primary("开始校准") {
                        instructions = false
                        session.calibrate()
                    }
                }.font(.subheadline)
            }
        }
        .alert("放弃这组训练？", isPresented: $confirmDiscard) {
            Button("放弃", role: .destructive, action: session.discard)
            Button("取消", role: .cancel) {}
        }
        .alert("蹲蹲", isPresented: Binding(get: { store.errorMessage != nil || session.errorMessage != nil }, set: { _ in
            session.errorMessage = nil
            store.errorMessage = nil
        })) {
            Button("好", role: .cancel) {}
        } message: { Text(session.errorMessage ?? store.errorMessage ?? "") }
    }

    private var home: some View {
        ScrollView {
            VStack(spacing: 12) {
                todayScore
                VStack(spacing: 8) {
                    if session.hasProfile {
                        primary("开始深蹲", action: session.start)
                        Button("重新校准") { instructions = true }
                            .font(.caption2)
                            .foregroundStyle(Color.muted)
                            .buttonStyle(.plain)
                    } else if session.profileUnavailable {
                        Text("暂时无法读取校准").font(.footnote)
                        primary("重新读取", action: session.refreshProfile)
                        Button("重新校准") { instructions = true }
                            .font(.caption2)
                            .foregroundStyle(Color.muted)
                            .buttonStyle(.plain)
                    } else {
                        primary("首次校准") { instructions = true }
                    }
                    #if DEBUG
                    let saved = session.traceFileCount
                    if saved > 0 {
                        Button("删除全部回放（\(saved) 份）", role: .destructive, action: session.deleteTraces).font(.footnote)
                    }
                    #endif
                }
            }
        }
    }

    private var todayScore: some View {
        let count = TrainingHistory(store.visibleWorkouts).sessions(on: .now).reduce(0) { $0 + $1.count }
        let goal = store.dailyGoal.total
        return VStack(spacing: 8) {
            HStack {
                Text("今日深蹲").font(.caption.bold())
                Spacer(minLength: 4)
                Text("目标 \(goal)").font(.caption2).foregroundStyle(Color.muted)
            }.lineLimit(1).minimumScaleFactor(0.65)
            ResultNumber(String(format: "%03ld", count)).frame(height: 58)
            GeometryReader { proxy in
                Color.ink.frame(width: proxy.size.width * min(1, CGFloat(count) / CGFloat(goal)))
            }.frame(height: 3).background(Color.line)
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel("今日深蹲 \(count) 次，每日目标 \(goal) 次")
    }

    private var calibration: some View {
        ScrollView {
            VStack(spacing: Spacing.inline) {
                Text("\(session.progress) / 3").font(.result(44)).foregroundStyle(accent)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .snappy, value: session.progress)
                Text(session.motionStatus).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(minHeight: 22)
                let missed = session.lastIssue == session.hint
                Text(missed ? "未计入：\(session.hint)" : session.hint)
                    .font(.footnote).foregroundStyle(missed ? Color.ink : .muted)
                    .frame(minHeight: 36)
                Button("取消", action: session.discard).font(.footnote)
            }
        }
    }

    private var training: some View {
        let paused = session.stage == .paused
        let previousToday = TrainingHistory(store.visibleWorkouts).sessions(on: .now).reduce(0) { $0 + $1.count }
        let todayTotal = previousToday + session.count
        let goal = store.dailyGoal
        let completedTodaySets = min(goal.sets, todayTotal / goal.repsPerSet)
        let remainder = todayTotal % goal.repsPerSet
        let currentSet = remainder == 0 && session.count > 0 ? goal.repsPerSet : remainder
        return ScrollView {
            VStack(spacing: Spacing.inline) {
                HStack {
                    Text(session.elapsed.clockText).monospacedDigit().font(.caption.bold())
                    Spacer(minLength: 4)
                    Text(paused ? "已暂停" : session.motionStatus).font(.caption2)
                }.lineLimit(1).minimumScaleFactor(0.65)
                Text("\(currentSet) / \(goal.repsPerSet)")
                    .font(.result(50))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .snappy, value: session.count)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("本组 \(currentSet) 次，共 \(goal.repsPerSet) 次")
                Text("今日 \(todayTotal) / \(goal.total) · \(completedTodaySets) / \(goal.sets) 组")
                    .font(.caption2).foregroundStyle(Color.muted)
                    .lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 8) {
                    Button(action: paused ? session.resume : session.pause) {
                        Image(systemName: paused ? "play.fill" : "pause.fill")
                    }.buttonStyle(PillStyle(fill: accent)).accessibilityLabel(paused ? "继续" : "暂停")
                    Button(action: session.finish) {
                        Image(systemName: "stop.fill")
                    }.buttonStyle(PillStyle()).accessibilityLabel("结束并核对")
                }
            }
        }
    }

    private var review: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text("核对次数 · \(session.elapsed.clockText)").font(.footnote).foregroundStyle(Color.muted)
                HStack(spacing: Spacing.inline) {
                    Button { session.adjust(-1) } label: { Image(systemName: "minus").frame(width: 38, height: 38).contentShape(Rectangle()) }
                        .disabled(session.count <= 0).accessibilityLabel("减少一次")
                    Text(String(session.count)).font(.result(42)).lineLimit(1).minimumScaleFactor(0.45)
                        .frame(maxWidth: .infinity).monospacedDigit().contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .snappy, value: session.count)
                    Button { session.adjust(1) } label: { Image(systemName: "plus").frame(width: 38, height: 38).contentShape(Rectangle()) }.accessibilityLabel("增加一次")
                }
                if let confidence = session.confidence {
                    Text(confidence >= 0.8 ? "动作较一致" : "动作有差异，请核对").font(.caption2).foregroundStyle(Color.muted)
                }
                if let message = session.reviewHint {
                    Text(message).font(.caption2).foregroundStyle(Color.muted)
                }
                primary("保存记录") {
                    if let workout = session.record(), store.save(workout) { session.discard() }
                }.disabled(session.count < 1)
                Button("放弃记录", role: .destructive) { confirmDiscard = true }.font(.footnote)
                #if DEBUG
                if session.canSaveTrace {
                    if session.traceSaved {
                        Label("已存到手表 · 共 \(session.traceFileCount) 份", systemImage: "tray.full").font(.footnote)
                            .foregroundStyle(Color.muted)
                    } else {
                        Button("保存本地回放", action: session.saveTrace).font(.footnote)
                        Text("保存最近一段前 2 分钟的动作信号和校准值。手表只留最近 3 份，不自动发送。")
                            .font(.caption2).foregroundStyle(Color.muted)
                    }
                }
                #endif
            }
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(PillStyle(fill: accent))
    }
}
