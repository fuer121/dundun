import SwiftUI

/// The caller owns account, backup and Apple Health state. No store access from the report.
struct SessionReport<HealthStatus: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let workout: Workout
    let backedUp: Bool
    let activeOwner: String
    let readings: SessionReadings?
    @ViewBuilder let healthStatus: () -> HealthStatus

    var body: some View {
        let session = readings.flatMap { $0.matches(workout, activeOwner: activeOwner) ? $0 : nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SheetHeader(title: "训练详情")
                overview(energy: session?.activeKilocalories)
                VStack(alignment: .leading, spacing: Spacing.related) {
                    SessionHeartRate(start: workout.startedAt, readings: session)
                    healthStatus()
                }
                movement
                Rule()
                Note("备份不代表已计分。比赛成绩以竞赛页为准。")
            }.padding(Spacing.page)
        }
        .scrollBounceBehavior(.basedOnSize)
        .buttonStyle(.plain).background(Color.canvas)
        .presentationBackground(Color.canvas).presentationCornerRadius(0)
    }

    private func overview(energy: Double?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("成果概览").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                CodeLabel("SQUATS / REPS").accessibilityHidden(true)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ResultNumber(String(workout.count)).frame(maxHeight: 90)
                Text("次深蹲").font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("深蹲 \(workout.count) 次")
            Rule(color: .canvas, width: 2)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
            layout { metrics(energy: energy) }
            Rule(color: .canvas, width: 1)
            LabeledContent("开始时间") {
                Text(workout.startedAt, format: .dateTime.year().month().day().hour().minute())
            }.font(.subheadline.weight(.medium)).foregroundStyle(Color.canvas)
            Label(backedUp ? "已存手机 · 云端已备份" : "已存手机 · 待备份",
                  systemImage: backedUp ? "checkmark.icloud" : "icloud.and.arrow.up")
                .font(.subheadline.bold())
        }.padding(16).foregroundStyle(Color.canvas).background(Color.volt)
    }

    @ViewBuilder private func metrics(energy: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("训练用时").font(.caption.bold())
            Text(workout.duration.clockText).font(.result(30)).lineLimit(1).minimumScaleFactor(0.65)
                .accessibilityLabel(Text(Duration.seconds(Int(workout.duration)), format: .units(allowed: [.hours, .minutes, .seconds])))
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
        VStack(alignment: .leading, spacing: 2) {
            Text("活动能量").font(.caption.bold())
            if let energy {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(energy, format: .number.precision(.fractionLength(0...1))).font(.result(30))
                    Text("千卡").font(.caption.bold())
                }
            } else {
                Text("暂无数据").font(.headline).frame(minHeight: 36)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private var movement: some View {
        VStack(alignment: .leading, spacing: 12) {
            Subhead(title: "动作分析", code: "MOTION")
            Rule()
            if let confidence = workout.confidence {
                LabeledContent("动作一致性") {
                    Text(confidence >= 0.8 ? "较一致" : "有差异").foregroundStyle(Color.volt)
                }.font(.headline)
                Note("一致性反映手腕动作与校准时的接近程度，不代表计数准确率或姿势评分。")
            } else {
                Note("本场暂无动作一致性数据。")
            }
        }
    }
}
