import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: WorkoutStore
    let editGoal: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.group) {
                VStack(alignment: .leading, spacing: 12) {
                    PageTitle("我的")
                    TrainingBox()
                    AccountRow()
                }
                VStack(spacing: 0) {
                    let goal = store.dailyGoal
                    Button(action: editGoal) { MenuRow(title: "每日目标", value: "\(goal.sets) 组 × \(goal.repsPerSet) 次") }
                    HealthChoiceRow()
                    NavigationLink { WatchInstallGuide() } label: { MenuRow(title: "手表安装指南", value: store.status.rawValue) }
                    NavigationLink { GuideContent() } label: { MenuRow(title: "深蹲计数指南") }
                    NavigationLink {
                        Page(title: "数据与隐私") {
                            Text("训练记录默认保存在手表和配对的 iPhone 上。手表仅在校准和训练时处理动作数据，不自动保存原始轨迹。")
                                .lineSpacing(4)
                            NavigationLink { AccountDocument(title: "隐私政策") } label: { MenuRow(title: "隐私政策") }
                        }
                    } label: {
                        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                        MenuRow(title: "关于与隐私", value: version.map { "v" + $0 } ?? "")
                    }
                }
            }.padding(Spacing.page)
        }
    }
}

private struct HealthChoiceRow: View {
    @EnvironmentObject private var store: WorkoutStore
    @State private var showOptions = false
    private var enabled: Bool { store.healthChoice?.enabled == true }

    var body: some View {
        Button { showOptions = true } label: {
            MenuRow(title: enabled ? "Apple 健康" : "连接 Apple 健康", value: enabled ? "已选择开启" : "")
        }
        .confirmationDialog("按场保存到 Apple 健康", isPresented: $showOptions, titleVisibility: .visible) {
            Button(enabled ? "关闭按场保存" : "连接 Apple 健康") { store.setHealthEnabled(!enabled) }
            Button("取消", role: .cancel) {}
        } message: {
            Text(enabled
                 ? "设置在手表收到后生效。打开手表端核对「体能训练」权限。关闭后保留已写入的训练，仍可正常计数。"
                 : "手表收到设置并获准后，从下一场起，每次确认保存都会写入一场训练，可在「健身」回看。心率与活动能量按授权采集。不补写以前的记录。")
        }
    }
}

private struct TrainingBox: View {
    @EnvironmentObject private var store: WorkoutStore
    private var identity: String {
        switch store.login?.provider {
        case "apple": "Apple 账户"
        case "phone": "手机号账户"
        case "wechat": "微信账户"
        default: "本机记录"
        }
    }

    var body: some View {
        let member = store.accounts.active.member
        VStack(spacing: 0) {
            HStack {
                CodeLabel("SQUAT / TRAINING")
                Spacer()
                CodeLabel("MEMBER")
            }
            .foregroundStyle(Color.stock)
            .padding(.horizontal, 20).frame(height: 48).background(Color.lid).padding(.horizontal, -6)
            HStack(spacing: Spacing.related) {
                MemberAvatar(value: member?.avatar).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 8) {
                    Text("DUNDUN").font(.result(32))
                    Text(member?.nickname ?? "蹲蹲").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    Rule(color: .black, width: 2)
                    Text(identity).font(.caption.bold())
                    Serial(value: member?.number ?? Bundle.main.bundleIdentifier ?? "DUNDUN")
                }.padding(12).frame(maxWidth: .infinity).background(Color.stock)
            }
            .padding(.horizontal, 14).padding(.vertical, Spacing.page)
            .background(Color.box)
        }.foregroundStyle(Color.canvas)
    }
}

struct SheetHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack {
            PageTitle(title)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.title3.bold()).frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("关闭")
        }
    }
}

struct GoalSheet: View {
    @EnvironmentObject private var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    @State var draft: DailyGoal
    private let presets = [DailyGoal(sets: 3, repsPerSet: 10), .standard,
                           DailyGoal(sets: 4, repsPerSet: 15), DailyGoal(sets: 5, repsPerSet: 20)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.group) {
                SheetHeader(title: "每日目标")
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        CodeLabel("DAILY / REPS")
                        Spacer()
                        Text("每天深蹲次数").font(.caption.bold())
                    }.foregroundStyle(Color.muted)
                    ResultNumber(String(format: "%03ld", draft.total)).accessibilityLabel("每天 \(draft.total) 次")
                }
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ForEach(presets.indices, id: \.self) { index in
                            let preset = presets[index]
                            Button { draft = preset } label: {
                                Text("\(preset.sets) × \(preset.repsPerSet)").lineLimit(1).minimumScaleFactor(0.65)
                                    .frame(maxWidth: .infinity).textTab(active: draft == preset)
                            }.accessibilityLabel("\(preset.sets) 组，每组 \(preset.repsPerSet) 次")
                        }
                    }
                    adjustment("每日组数", value: $draft.sets, unit: "组", range: DailyGoal.setRange)
                    Rule()
                    adjustment("每组次数", value: $draft.repsPerSet, unit: "次", range: DailyGoal.repRange)
                    Note("手表收到新目标后，从下一场训练开始使用。训练中的目标不变。")
                }
                Button("保存", action: save).buttonStyle(PillStyle(fill: .volt))
            }.padding(Spacing.page)
        }.scrollBounceBehavior(.basedOnSize).buttonStyle(.plain).sensoryFeedback(.selection, trigger: draft)
            .presentationBackground(Color.canvas).presentationCornerRadius(0)
    }

    private func adjustment(_ title: String, value: Binding<Int>, unit: String, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.headline)
            Spacer(minLength: 0)
            Text(String(value.wrappedValue)).font(.result(30))
            Stepper(title, value: value, in: range).labelsHidden()
                .accessibilityValue("\(value.wrappedValue) \(unit)")
        }.frame(minHeight: 52)
    }

    private func save() {
        guard draft != store.dailyGoal else { dismiss(); return }
        if store.updateProfile({ $0.dailyGoal = draft; $0.changed = true }) { dismiss() }
    }
}

struct GuideSheet: View {
    @EnvironmentObject private var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Group {
                if store.status.installed { GuideContent() } else { WatchInstallGuide() }
            }.toolbar { Button("完成") { dismiss() } }
        }.presentationBackground(Color.canvas).presentationCornerRadius(0)
    }
}

private struct WatchInstallGuide: View {
    @EnvironmentObject private var store: WorkoutStore
    @State private var checked = false
    private var introduction: String {
        switch store.status {
        case .unpaired: "将手表靠近 iPhone，在 Watch App 点「开始配对」。已配对可跳过。"
        case .needsInstall: "手表已配对，在 iPhone 上继续安装。"
        case .waiting, .connected: "按下手表的数码表冠，打开「蹲蹲」。"
        default: "如果还没配对，请先在 iPhone 的 Watch App 中完成配对。"
        }
    }
    var body: some View {
        Page(title: "手表安装指南") {
            VStack(alignment: .leading, spacing: 12) {
                Label(store.status.installed ? "手表端已安装" : store.status.rawValue, systemImage: "applewatch").font(.headline)
                Note(introduction)
            }
            GuideStep(1, "打开 iPhone 上的 Watch App", "点左下角「我的手表」，滑到底部点「App」。若已看到「可用 App」，直接看下一步。")
            GuideStep(2, "在「可用 App」里找到蹲蹲", "点右侧的「安装」，让手表靠近 iPhone，等待安装完成。")
            GuideStep(3, "在手表上打开蹲蹲", "按下数码表冠，点黄绿色底、戴墨镜的猴子图标。")
            if !store.status.installed {
                VStack(alignment: .leading, spacing: 12) {
                    Button("检查安装状态") { store.refresh(); checked = true }.buttonStyle(PillStyle(fill: .volt))
                    if checked { Note("暂时未确认安装，请到 Watch App 查看手表的配对与安装状态。") }
                }
            }
            NavigationLink { GuideContent() } label: { MenuRow(title: "首次校准与深蹲计数") }
        }.onChange(of: store.status) { _, _ in checked = false }
    }
}

private struct GuideContent: View {
    @EnvironmentObject private var store: WorkoutStore
    var body: some View {
        Page(title: "深蹲计数指南") {
            Label(store.status.rawValue, systemImage: "applewatch").font(.headline).foregroundStyle(Color.volt)
            GuideStep(1, "在手表上打开「蹲蹲」", "点「首次校准」，允许使用运动数据和体能训练会话，放下手腕也能计数。")
            GuideStep(2, "站稳，双手贴近胸前", "双脚与肩同宽，臀部向后坐，膝盖朝向脚尖。脚跟着地，避免挥臂。")
            GuideStep(3, "做 3 次深蹲", "每次起身后稍停。手表学习动作幅度和节奏，无法判断膝盖和背部姿势。校准不计入训练。")
            GuideStep(4, "可选：连接 Apple 健康", "直接开练即可跳过。之后可在「我的」或训练详情开启。手表收到选择后，在开练时按提示授权。每次确认保存对应一场训练。")
            GuideStep(5, "开始训练，结束后核对", "每计一次，手表会轻触提醒。暂停时继续计时，停止计数。点结束就停止计时，核对和等待保存不计入。可用加减按钮修正次数，同一天可跨场凑组。")
            GuideStep(6, "查看保存状态", "离线时先存手表，重连后自动传到手机。手表显示「手机已收」后，可在手机训练详情查看云端备份状态。")
        }
    }
}

private struct GuideStep: View {
    let number: Int
    let title: String
    let text: String
    init(_ number: Int, _ title: String, _ text: String) {
        self.number = number; self.title = title; self.text = text
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Rule()
            HStack(alignment: .top, spacing: 12) {
                Text(String(format: "%02d", number)).font(.result(30)).foregroundStyle(Color.captionInk)
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.headline)
                    Note(text)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct SessionDetail: View {
    let workout: Workout
    @EnvironmentObject private var store: WorkoutStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.group) {
                SheetHeader(title: "训练详情")
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("自动识别"); Spacer(); Text("最终确认")
                    }.font(.caption.bold()).foregroundStyle(Color.muted)
                    comparison
                    let change = workout.count - workout.detected
                    Text(change == 0 ? "保留了手表识别的次数。" : "手动\(change < 0 ? "减去" : "增加")了 \(abs(change)) 次。")
                        .font(.heading(20)).padding(.top, 8)
                    let backedUp = store.accounts.active.uploaded.contains(workout.id)
                    Text(backedUp ? "已存手机 · 云端已备份" : "已存手机 · 待备份")
                        .font(.subheadline).foregroundStyle(Color.muted)
                }
                VStack(spacing: 12) {
                    HStack { CodeLabel("SESSION / DATA"); Spacer(); Text("训练数据").font(.caption.bold()) }
                    Rule(color: .black, width: 2)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("开始时间").font(.caption.bold())
                            Text(workout.startedAt, format: .dateTime.locale(Locale(identifier: "en_GB")).hour().minute()).font(.result(30))
                            Text(workout.startedAt, format: .dateTime.year().month().day()).font(.caption)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Color.black.frame(width: 1)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("训练总时长").font(.caption.bold())
                            Text(workout.duration.clockText).font(.result(30)).lineLimit(1).minimumScaleFactor(0.55)
                            CodeLabel(workout.duration >= 3600 ? "H / MIN / SEC" : "MIN / SEC")
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.fixedSize(horizontal: false, vertical: true)
                    if let confidence = workout.confidence {
                        Rule(color: .black, width: 1)
                        HStack { Text("动作一致性"); Spacer(); Text(confidence >= 0.8 ? "较一致" : "有差异") }.font(.subheadline.bold())
                    }
                    Rule(color: .black, width: 1)
                    Serial(value: workout.id.uuidString)
                }.padding(16).foregroundStyle(Color.canvas).background(Color.stock)
                Note("备份不代表已计分。比赛成绩以竞赛页为准。")
                HealthChoiceRow()
                if workout.confidence != nil {
                    Note("一致性反映手腕动作与校准时的接近程度，不代表计数准确率或姿势评分。")
                }
            }.padding(Spacing.page)
        }.buttonStyle(.plain).presentationBackground(Color.canvas).presentationCornerRadius(0)
    }

    private var comparison: some View {
        let before = ResultNumber(String(workout.detected))
        let after = ResultNumber(String(workout.count))
        return Color.clear.aspectRatio(before.ratio + after.ratio + 0.85, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let h = proxy.size.height
                    HStack(spacing: h * 0.1) {
                        before.foregroundStyle(Color.captionInk).frame(width: h * before.ratio)
                        Image(systemName: "arrow.right").resizable().scaledToFit().fontWeight(.black)
                            .foregroundStyle(Color.volt).frame(width: h * 0.65)
                        after.frame(width: h * after.ratio)
                    }
                }
            }.accessibilityElement(children: .ignore)
            .accessibilityLabel("自动识别 \(workout.detected) 次，最终确认 \(workout.count) 次")
    }
}
