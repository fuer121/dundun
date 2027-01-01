import SwiftUI

@main
struct WatchApp: App {
    @StateObject private var controller = WorkoutController(store: WorkoutStore())
    private var store: WorkoutStore { controller.store }
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            WatchHome(session: controller, store: store)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .task(id: phase) {
                    if phase == .active { await controller.reconcileHealth() }
                }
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
    @Environment(\.scenePhase) private var phase
    @State private var today = Date.now
    private let accent = Color.volt
    @State private var instructions = false
    @State private var confirmDiscard = false
    @State private var confirmDisconnect = false
    @AppStorage("skippedHealthIntro") private var skippedHealthIntro = false

    var body: some View {
        Group {
            switch session.stage {
            case .home where !store.canTrain, .calibrated where !store.canTrain:
                VStack(spacing: 10) {
                    Image(systemName: "iphone").font(.largeTitle).foregroundStyle(accent)
                    Text("请先在 iPhone 登录").font(.headline)
                    Text("打开蹲蹲并完善个人资料，连接手表后即可训练。")
                        .font(.footnote).foregroundStyle(Color.muted)
                }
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
                            startButton
                            if let reason = session.lastIssue {
                                Text("上次未计入的提示").font(.caption2).foregroundStyle(Color.muted)
                                Text(reason).font(.footnote)
                            }
                            Button("稍后再练", action: session.discard)
                        }
                    }
                }
            case .training, .paused, .review:
                if let context = session.context, session.canReview {
                    let progress = context.progress(current: session.count)
                    let day = Calendar.current.isDate(context.startedAt, inSameDayAs: today) ? "今日" : "开练日"
                    if session.stage == .review { review(progress, day: day) }
                    else { training(progress, day: day) }
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            Text("本场待核对").font(.headline)
                            Text("请在 iPhone 登录开练时的账户，连接手表后核对并保存。")
                                .font(.footnote).foregroundStyle(Color.muted)
                            Button("放弃本场", role: .destructive) { confirmDiscard = true }.font(.footnote)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .buttonStyle(.plain)
        .foregroundStyle(Color.ink)
        .background(Color.canvas.ignoresSafeArea())
        .multilineTextAlignment(.center)
        .animation(reduceMotion ? nil : .snappy, value: session.stage)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = .now }
        .onChange(of: phase) { _, phase in if phase == .active { today = .now } }
        .onChange(of: store.canTrain) { _, allowed in
            if !allowed { instructions = false }
        }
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
        .alert("关闭健康保存？", isPresented: $confirmDisconnect) {
            Button("关闭", role: .destructive) { store.setHealthEnabled(false) }
            Button("取消", role: .cancel) {}
        } message: { Text("保留已写入的训练。可在 iPhone 的「我的」中重新开启。") }
        .alert("放弃本次训练？", isPresented: $confirmDiscard) {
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
        let delivery = store.archive.deliveryCounts(for: store.ownership)
        return ScrollView {
            VStack(spacing: 8) {
                todayScore
                if delivery.pending > 0 {
                    Text("已存手表 · \(delivery.pending) 场待传手机")
                        .font(.caption2).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.75)
                }
                if delivery.review > 0 {
                    Text("手机已收 · \(delivery.review) 场待核对")
                        .font(.caption2).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.75)
                } else if delivery.pending == 0 && delivery.received > 0 {
                    Text("手机已收 · 累计 \(delivery.received) 场")
                        .font(.caption2).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.75)
                }
                let pendingHealth = store.archive.healthIDs(.unconfirmed, owner: store.ownership.active).count
                let failedHealth = store.archive.healthIDs(.failed, owner: store.ownership.active).count
                if pendingHealth > 0 {
                    Text("蹲蹲已保存 · \(pendingHealth) 场健康写入待确认").font(.caption2)
                }
                if failedHealth > 0 {
                    Text("蹲蹲已保存 · \(failedHealth) 场未写入健康").font(.caption2)
                }
                VStack(spacing: 8) {
                    if session.hasProfile {
                        startButton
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

    private var startButton: some View {
        let introduce = store.healthChoice == nil && !skippedHealthIntro
        let title = store.dailyProgress(on: today).goalReached ? "继续深蹲" : "开始深蹲"
        return VStack(spacing: 8) {
            primary(title) {
                if introduce { skippedHealthIntro = true }
                session.start()
            }
            if introduce {
                HealthIntroduction {
                    store.setHealthEnabled(true)
                    session.start()
                }
            } else if store.healthChoice?.enabled == true {
                Button("健康按场保存 · 关闭") { confirmDisconnect = true }
                    .font(.caption2).foregroundStyle(Color.muted)
            }
        }
    }

    private var todayScore: some View {
        let progress = store.dailyProgress(on: today)
        let count = progress.total
        let goal = progress.goal.total
        return VStack(spacing: 8) {
            HStack {
                Text(progress.goalReached ? "今日目标完成" : "今日深蹲").font(.caption.bold())
                Spacer(minLength: 4)
                Text(progress.goalReached ? "\(progress.completedSets) / \(progress.goal.sets) 组" : "目标 \(goal)")
                    .font(.caption2).foregroundStyle(Color.muted)
            }.lineLimit(1).minimumScaleFactor(0.65)
            ResultNumber(String(format: "%03ld", count)).frame(height: 48)
            GeometryReader { proxy in
                Color.ink.frame(width: proxy.size.width * min(1, CGFloat(count) / CGFloat(goal)))
            }.frame(height: 3).background(Color.line)
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel("今日深蹲 \(count) 次，每日目标 \(goal) 次，已完成 \(progress.completedSets) 组\(progress.goalReached ? "，今日目标完成" : "")")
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

    private func training(_ progress: DailyProgress, day: String) -> some View {
        let paused = session.stage == .paused
        let goal = progress.goal
        let currentSet = progress.repsInSet
        return ScrollView {
            VStack(spacing: Spacing.inline) {
                HStack {
                    Text(session.elapsed.clockText).monospacedDigit().font(.caption.bold())
                    Spacer(minLength: 4)
                    Text(paused ? "计数已暂停" : session.motionStatus).font(.caption2)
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
                    .overlay {
                        if let celebration = session.celebration, celebration == progress.completion {
                            SetCelebration(completion: celebration, day: day)
                                .id(celebration)
                                .task {
                                    do { try await Task.sleep(for: .seconds(celebration == .dailyGoal ? 2.4 : 1.6)) }
                                    catch { return }
                                    session.celebration = nil
                                }
                        }
                    }
                HStack(spacing: 3) {
                    if progress.goalReached {
                        Image(systemName: "checkmark.circle.fill").accessibilityLabel("\(day)目标完成")
                    }
                    Text("\(day) \(progress.total) / \(goal.total) · \(progress.completedSets) / \(goal.sets) 组")
                }
                .font(.caption2).foregroundStyle(progress.goalReached ? Color.ink : .muted)
                .lineLimit(1).minimumScaleFactor(0.65)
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

    private func review(_ progress: DailyProgress, day: String) -> some View {
        ScrollView {
            VStack(spacing: Spacing.inline) {
                Text("核对次数 · \(session.elapsed.clockText)").font(.footnote).foregroundStyle(Color.muted)
                HStack(spacing: Spacing.inline) {
                    Button { session.adjust(-1) } label: { Image(systemName: "minus").frame(width: 38, height: 38).contentShape(Rectangle()) }
                        .disabled(session.count <= 0).accessibilityLabel("减少一次")
                    Text(String(session.count)).font(.result(38)).lineLimit(1).minimumScaleFactor(0.45)
                        .frame(maxWidth: .infinity).monospacedDigit().contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .snappy, value: session.count)
                    Button { session.adjust(1) } label: { Image(systemName: "plus").frame(width: 38, height: 38).contentShape(Rectangle()) }.accessibilityLabel("增加一次")
                }
                if progress.goalReached {
                    Text("\(day)目标完成 · \(progress.completedSets) / \(progress.goal.sets) 组")
                        .font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                }
                if let confidence = session.confidence {
                    Text(confidence >= 0.8 ? "动作较一致" : "动作有差异，请核对").font(.caption2).foregroundStyle(Color.muted)
                }
                if let message = session.reviewHint {
                    Text(message).font(.caption2).foregroundStyle(Color.muted)
                }
                primary("保存记录", action: session.save).disabled(session.count < 1)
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

private struct HealthIntroduction: View {
    let connect: () -> Void
    var body: some View {
        VStack(spacing: 6) {
            Button("连接 Apple 健康并开练", action: connect)
                .font(.footnote.bold()).foregroundStyle(Color.volt)
            Text("可选。保存后可在「健身」回看本场，按授权采集心率和活动能量。直接开练即可跳过。")
                .font(.caption2).foregroundStyle(Color.muted)
        }
    }
}

#Preview("首次正式训练") {
    HealthIntroduction {}.multilineTextAlignment(.center).buttonStyle(.plain)
}

private struct SetCelebration: View {
    let completion: DailyProgress.Completion
    var day = "今日"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launched = false

    private var message: (symbol: String, title: String) {
        switch completion {
        case .set(let number): ("checkmark.circle.fill", "第 \(number) 组完成！")
        case .dailyGoal: ("trophy.fill", "\(day)目标完成！")
        case .extraSet(let number): ("bolt.fill", "加练第 \(number) 组完成！")
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                if !reduceMotion {
                    ForEach([-1, 1], id: \.self) { side in
                        ForEach(-1...1, id: \.self) { row in
                            Rectangle()
                                .frame(width: launched ? 4 : 12, height: 2)
                                .rotationEffect(.degrees(Double(side * row) * 24))
                                .offset(x: CGFloat(side) * (launched ? 48 : 18),
                                        y: CGFloat(row) * (launched ? 13 : 4))
                                .opacity(launched ? 0 : 1)
                                .animation(.easeOut(duration: 0.65), value: launched)
                        }
                    }
                }
                Image(systemName: message.symbol)
                    .font(.system(size: 26, weight: .bold))
                    .scaleEffect(launched || reduceMotion ? 1 : 0.35)
                    .animation(.spring(duration: 0.5, bounce: 0.5), value: launched)
            }.foregroundStyle(Color.volt)
            Text(message.title).font(.heading(18)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.canvas)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore).accessibilityLabel(message.title)
        .onAppear { if !reduceMotion { launched = true } }
    }
}

#Preview("今日目标完成") {
    SetCelebration(completion: .dailyGoal).frame(height: 60)
}

#Preview("加练") {
    SetCelebration(completion: .extraSet(1)).frame(height: 60)
}
