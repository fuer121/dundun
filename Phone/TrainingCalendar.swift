import SwiftUI

struct TrainingCalendar: View {
    let history: TrainingHistory
    let goal: Int
    @Binding var selected: Date
    @Binding var expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var detail: Workout?
    @State private var pageEdge: Edge?

    private var calendar: Calendar { history.calendar }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    private var animation: Animation? { reduceMotion ? nil : .snappy(duration: 0.32) }
    private var isCurrentPeriod: Bool {
        calendar.isDate(selected, equalTo: .now, toGranularity: .month)
    }

    var body: some View {
        let sessions = history.sessions(on: selected)
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.group) {
                VStack(alignment: .leading, spacing: 12) {
                    PageTitle("训练日历")
                    calendarGrid
                }
                Splits(history: history, ending: selected)
                VStack(spacing: 12) {
                    HStack {
                        Text(selected, format: .dateTime.month().day()).font(.heading(20))
                        Spacer()
                        if !sessions.isEmpty {
                            Text("\(sessions.count) 条记录 · \(sessions.reduce(0) { $0 + $1.duration }.clockText)")
                                .font(.subheadline.bold()).foregroundStyle(Color.muted)
                        }
                    }
                    Rule()
                    if sessions.isEmpty {
                        Note("这一天没有训练记录。")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        SessionRows(sessions: sessions, detail: $detail)
                    }
                }
            }.padding(Spacing.page)
        }.sensoryFeedback(.selection, trigger: selected)
    }

    private var calendarGrid: some View {
        let days: [Date?] = expanded ? history.days(inMonthOf: selected) : recentDays
        return VStack(spacing: Spacing.related) {
            header
                .padding(.vertical, -Spacing.inline)
            if expanded {
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { text in
                        Text(text).font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                            .accessibilityHidden(true)
                    }
                }
            } else {
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(recentDays, id: \.self) { day in
                        Text(day, format: .dateTime.weekday(.narrow))
                            .font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                            .accessibilityHidden(true)
                    }
                }
            }
            ZStack(alignment: .top) {
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(days.indices, id: \.self) { index in
                        if let day = days[index] { cell(day) } else { Color.clear.frame(height: 44) }
                    }
                }
                .id(days)
                .transition(pageEdge.map { AnyTransition.push(from: $0) } ?? .opacity)
            }.clipped()
                .padding(.vertical, -Spacing.inline)
        }
        .contentShape(Rectangle())
        .sensoryFeedback(.selection, trigger: expanded)
        .simultaneousGesture(DragGesture(minimumDistance: 28).onEnded { drag in
            if abs(drag.translation.width) > abs(drag.translation.height) * 2 {
                move(drag.translation.width < 0 ? 1 : -1)
            }
        })
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button {
                pageEdge = nil
                let willExpand = !expanded
                withAnimation(animation) {
                    expanded = willExpand
                    if !willExpand && !isInRecentWindow(selected) { selected = .now }
                }
            } label: {
                HStack(spacing: Spacing.inline) {
                    Text(expanded ? selected.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).year().month(.wide)) : "最近 7 天")
                        .font(.system(size: 18, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                    Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(Color.muted)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityHint(expanded ? "收起月历" : "展开当月")
            Spacer(minLength: Spacing.related)
            if expanded && !calendar.isDateInToday(selected) {
                Button {
                    select(.now, from: .trailing)
                } label: {
                    Text("今天").font(.subheadline.bold()).foregroundStyle(Color.ink)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .transition(.opacity)
            }
            if expanded {
                arrow(-1)
                arrow(1).disabled(isCurrentPeriod).opacity(isCurrentPeriod ? 0.35 : 1)
            }
        }.foregroundStyle(Color.ink)
    }

    private func cell(_ day: Date) -> some View {
        let total = history.sessions(on: day).reduce(0) { $0 + $1.count }
        let isSelected = calendar.isDate(day, inSameDayAs: selected)
        let future = calendar.startOfDay(for: day) > calendar.startOfDay(for: .now)
        let target = max(goal, 1)
        let progress = min(1, CGFloat(total) / CGFloat(target))
        return Button { select(day) } label: {
            VStack(spacing: 3) {
                HStack(spacing: 0) {
                    Text(String(calendar.component(.day, from: day)))
                        .font(.system(size: 16, weight: .semibold)).monospacedDigit()
                        .overlay(alignment: .topTrailing) {
                            if total > target {
                                Text("+").font(.system(size: 10, weight: .heavy)).offset(x: 7, y: -2)
                            }
                        }
                }
                .foregroundStyle(future ? Color.captionInk : isSelected ? .canvas : .ink)
                ZStack(alignment: .leading) {
                    (isSelected ? Color.muted : Color.line)
                    (isSelected ? Color.canvas : Color.ink).frame(width: 24 * progress)
                }.frame(width: 24, height: 3).opacity(future ? 0 : 1)
            }
            .frame(width: 36, height: 38)
            .background(isSelected ? Color.ink : Color.clear)
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .disabled(future)
        .accessibilityLabel(Text(day, format: .dateTime.month().day().weekday()))
        .accessibilityValue(future ? "未来日期" : daySummary(total: total, target: target))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func daySummary(total: Int, target: Int) -> String {
        let count = "深蹲 \(total) 次"
        if total > target { return "\(count)，超出目标 \(total - target) 次" }
        if total == target { return "\(count)，已达标" }
        return "\(count)，距目标还差 \(target - total) 次"
    }

    private var recentDays: [Date] {
        let today = calendar.startOfDay(for: .now)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - 6, to: today) }
    }

    private func isInRecentWindow(_ day: Date) -> Bool {
        recentDays.contains { calendar.isDate($0, inSameDayAs: day) }
    }

    private func arrow(_ direction: Int) -> some View {
        Button { move(direction) } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.footnote.bold()).frame(width: 36, height: 36)
                .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
        }.accessibilityLabel(direction < 0 ? "上个月" : "下个月")
    }

    private func move(_ direction: Int) {
        guard expanded, let next = calendar.date(byAdding: .month, value: direction, to: selected) else { return }
        if direction > 0 && isCurrentPeriod { return }
        select(min(next, .now), from: direction < 0 ? .leading : .trailing)
    }

    private func select(_ day: Date, from edge: Edge? = nil) {
        guard !calendar.isDate(day, inSameDayAs: selected) else { return }
        pageEdge = reduceMotion ? nil : edge
        withAnimation(animation) { selected = day }
    }
}

private struct Splits: View {
    let history: TrainingHistory
    let ending: Date

    var body: some View {
        let days = (-13...0).compactMap { history.calendar.date(byAdding: .day, value: $0, to: ending) }
        let counts = days.map { history.sessions(on: $0).reduce(0) { $0 + $1.count } }
        let peak = CGFloat(max(1, counts.max() ?? 0))
        VStack(spacing: 12) {
            Subhead(title: "近 14 天", code: "D1 – D14 / REPS")
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(days.indices, id: \.self) { index in
                    let last = index == days.count - 1
                    let value = counts[index]
                    let height = CGFloat(value) / peak * 72
                    VStack(spacing: 4) {
                        Text(String(value)).font(.result(14)).foregroundStyle(last ? Color.ink : .muted)
                            .lineLimit(1).minimumScaleFactor(0.25)
                        (last ? Color.volt : Color.captionInk).frame(height: max(1, height))
                        Text("D\(index + 1)").font(.custom("HelveticaNeue-Bold", fixedSize: 10))
                            .foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(minWidth: 0, maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(days[index], format: .dateTime.month().day()))
                        .accessibilityValue("\(value) 次")
                }
            }.frame(height: 112, alignment: .bottom)
        }
    }
}
