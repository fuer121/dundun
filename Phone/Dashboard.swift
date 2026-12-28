import SwiftUI

private enum SectionTab: String, CaseIterable {
    case training = "训练", calendar = "日历", friends = "好友", profile = "我的"
    var icon: String {
        switch self {
        case .training: "chart.bar.fill"
        case .calendar: "calendar"
        case .friends: "person.2.fill"
        case .profile: "person.crop.square"
        }
    }
}

struct Dashboard: View {
    let workouts: [Workout]
    @EnvironmentObject private var store: WorkoutStore
    @Environment(\.scenePhase) private var phase
    @State private var selected = Date.now
    @State private var today = Date.now
    @State private var expanded = true
    @State private var tab = SectionTab.training
    @State private var period = Period.day
    @State private var showGoal = false
    @State private var showGuide = false
    @State private var detail: Workout?

    init(workouts: [Workout]) {
        self.workouts = workouts
        #if DEBUG && targetEnvironment(simulator)
        // Preview the same screens with the isolated, opt-in simulator history.
        let args = CommandLine.arguments
        if args.contains("-demo") {
            if args.contains("-calendar") { _tab = State(initialValue: .calendar) }
            if args.contains("-profile") { _tab = State(initialValue: .profile) }
            if args.contains("-goal") { _showGoal = State(initialValue: true) }
            if args.contains("-detail") { _detail = State(initialValue: workouts.first { $0.detected != $0.count }) }
        }
        #endif
    }

    var body: some View {
        let history = TrainingHistory(workouts)
        Group {
            switch tab {
            case .training:
                DailySummary(workouts: workouts, today: today, period: $period, detail: $detail,
                             editGoal: { showGoal = true }, guide: { showGuide = true }) { date in
                    selected = date
                    expanded = true
                    tab = .calendar
                }
            case .calendar:
                TrainingCalendar(history: history, goal: store.dailyGoal.total, selected: $selected,
                                 expanded: $expanded, detail: $detail)
            case .friends:
                if let session = store.login {
                    FriendsView(session: session).id(session.id)
                } else {
                    FriendsWelcome()
                }
            case .profile:
                SettingsView(editGoal: { showGoal = true })
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { tabs }
        .background(Color.canvas).foregroundStyle(Color.ink).buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: tab)
        .sheet(isPresented: $showGoal) { GoalSheet(draft: store.dailyGoal) }
        .sheet(isPresented: $showGuide) { GuideSheet() }
        .sheet(item: $detail) { SessionDetail(workout: $0) }
        .onChange(of: store.accounts.ownership.active) { showGoal = false; detail = nil; selected = .now }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshDay() }
        .onChange(of: phase) { _, phase in if phase == .active { refreshDay() } }
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            Rule()
            HStack(spacing: 0) {
                ForEach(SectionTab.allCases, id: \.self) { item in
                    Button { tab = item } label: {
                        VStack(spacing: 4) {
                            Image(systemName: item.icon).font(.system(size: 20, weight: .medium)).frame(height: 23)
                            Text(item.rawValue).font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(tab == item ? Color.ink : Color.captionInk)
                        .frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
                    }.accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }
        }.background(Color.canvas.ignoresSafeArea())
    }

    private func refreshDay() {
        let calendar = Calendar.current
        if !calendar.isDateInToday(today), calendar.isDate(selected, inSameDayAs: today) { selected = .now }
        today = .now
    }
}
