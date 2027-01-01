import Charts
import SwiftUI

struct SessionHeartRate: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let start: Date
    let readings: SessionReadings?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Subhead(title: "心率分析", code: "BPM")
            if let readings, !readings.segments.isEmpty {
                if let average = readings.average, let peak = readings.peak {
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                        : AnyLayout(HStackLayout(spacing: 16))
                    layout {
                        metric("平均", average)
                        metric("最高", peak)
                    }
                    plot(readings)
                } else {
                    Note("读数较少，仅显示本场测得的心率。")
                    let pulses = readings.segments.flatMap { $0 }
                    if pulses.count <= 4 {
                        ForEach(pulses.indices, id: \.self) { index in
                            let pulse = pulses[index]
                            LabeledContent(pulse.time.timeIntervalSince(start).clockText) {
                                Text("\(pulse.bpm, format: .number.precision(.fractionLength(0))) 次/分")
                            }.monospacedDigit()
                        }
                    } else {
                        plot(readings)
                    }
                }
            } else {
                Note("暂无心率数据")
            }
            if let readings, !readings.pauses.isEmpty {
                let intervals = readings.pauses.map { "\($0.lowerBound.clockText)–\($0.upperBound.clockText)" }
                Label("暂停  " + intervals.joined(separator: "、") + "（不计入用时）", systemImage: "pause.fill")
                    .font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
            }
        }
    }

    private func metric(_ title: String, _ value: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(title).font(.subheadline)
            Text(value, format: .number.precision(.fractionLength(0))).font(.result(30))
            Text("次/分").font(.caption).foregroundStyle(Color.muted)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func plot(_ readings: SessionReadings) -> some View {
        Chart {
            ForEach(readings.pauses.indices, id: \.self) { index in
                let pause = readings.pauses[index]
                RectangleMark(xStart: .value("暂停", pause.lowerBound), xEnd: .value("继续", pause.upperBound))
                    .foregroundStyle(Color.line)
                    .annotation(position: .overlay) {
                        Image(systemName: "pause.fill").font(.caption2).foregroundStyle(Color.muted)
                    }
                    .accessibilityHidden(true)
            }
            ForEach(readings.segments.indices, id: \.self) { index in
                let run = readings.segments[index]
                ForEach(run.indices, id: \.self) { offset in
                    let pulse = run[offset]
                    let seconds = pulse.time.timeIntervalSince(start)
                    if SessionReadings.canDrawLine(run) {
                        LineMark(x: .value("时间", seconds), y: .value("心率", pulse.bpm), series: .value("训练段", index))
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            .accessibilityLabel(Text(seconds.clockText))
                            .accessibilityValue("\(pulse.bpm, format: .number.precision(.fractionLength(0))) 次/分")
                    } else {
                        PointMark(x: .value("时间", seconds), y: .value("心率", pulse.bpm))
                            .accessibilityLabel(Text(seconds.clockText))
                            .accessibilityValue("\(pulse.bpm, format: .number.precision(.fractionLength(0))) 次/分")
                    }
                }.foregroundStyle(Color.volt)
            }
        }
        .chartXScale(domain: 0...readings.elapsed)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: [0, readings.elapsed / 2, readings.elapsed]) { value in
                if let seconds = value.as(Double.self) {
                    let anchor: UnitPoint = seconds == 0 ? .topLeading : seconds == readings.elapsed ? .topTrailing : .top
                    AxisValueLabel(anchor: anchor) { Text(seconds.clockText).monospacedDigit() }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
        .frame(height: 132)
    }
}
