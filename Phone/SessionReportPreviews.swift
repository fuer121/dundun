#if DEBUG && targetEnvironment(simulator)
import SwiftUI

enum ReportPreview: CaseIterable {
    case paused, legacy, noHeartRate, sparse, noEnergy, pending

    var page: some View {
        let start = Calendar(identifier: .gregorian).date(from: DateComponents(
            year: 2026, month: 12, day: 28, hour: 18, minute: 32))!
        let workout = Workout(id: UUID(uuidString: "00000000-0000-0000-0000-00000000002C")!,
                              startedAt: start, duration: self == .paused ? 105 : 120,
                              count: 20, detected: 23, confidence: self == .legacy ? nil : self == .sparse ? 0.75 : 0.91)
        return SessionReport(workout: workout, backedUp: self != .sparse, activeOwner: "preview",
                             readings: readings(workout)) {
            // Static examples of the connection slot; the live action belongs to HealthChoiceRow.
            switch self {
            case .legacy: MenuRow(title: "连接 Apple 健康")
            case .noHeartRate: MenuRow(title: "Apple 健康", value: "已选择开启")
            case .pending: Note("本场已保存，Apple 健康写入待确认。")
            default: EmptyView()
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .font(.custom("PingFangSC-Regular", size: 16, relativeTo: .body))
    }

    private func readings(_ workout: Workout) -> SessionReadings? {
        guard self != .legacy, self != .pending else { return nil }
        let time = workout.startedAt.addingTimeInterval
        let samples: [Double?]
        switch self {
        case .sparse: samples = [nil, 99, nil, nil, nil, nil, nil, nil, nil, 119]
        case .noHeartRate: samples = []
        default:
            samples = [94, 98, 105, 111, 114, 124, 122, 132, 138, 135, 137, 150,
                       146, 141, 121, 118, 125, 133, nil, nil, 142, 139, 127, 120]
        }
        return SessionReadings(workout: workout, owner: "preview", activeKilocalories: self == .noEnergy ? nil : 12.4,
                               endedAt: time(120), pauses: self == .paused ? [DateInterval(start: time(50), end: time(65))] : [],
                               pulses: samples.enumerated().compactMap { index, bpm in
                                   bpm.map { .init(time: time(Double(index * 5)), bpm: $0) }
                               })
    }
}

#Preview("本场暂停与读数缺口") { ReportPreview.paused.page }
#Preview("旧记录 · 未开启") { ReportPreview.legacy.page }
#Preview("已开启 · 无心率") { ReportPreview.noHeartRate.page }
#Preview("零散读数 · 待备份") { ReportPreview.sparse.page }
#Preview("缺活动千卡") { ReportPreview.noEnergy.page }
#Preview("健康写入待确认") { ReportPreview.pending.page }
#endif
