import SwiftUI

@main
struct PhoneApp: App {
    @StateObject private var store = WorkoutStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let session = store.login {
                    if store.sessionVerified, let member = store.accounts.active.member {
                        if member.isComplete {
                            NavigationStack {
                                Dashboard(workouts: history)
                                    .toolbar(.hidden, for: .navigationBar)
                            }
                        } else {
                            MemberEditor(session: session, member: member, onboarding: true)
                                .id(session.id)
                        }
                    } else {
                        SessionCheck()
                    }
                } else {
                    NavigationStack {
                        LoginView().toolbar(.hidden, for: .navigationBar)
                    }
                }
            }
            .environmentObject(store)
            .onOpenURL { WeChat.shared.open($0) }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { WeChat.shared.open($0) }
            .preferredColorScheme(.dark)
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .tint(.ink)
            .font(.custom("PingFangSC-Regular", size: 16, relativeTo: .body))
            .onChange(of: phase, initial: true) { _, phase in
                if phase == .active { store.refresh(); store.syncAccount(checkSession: true) }
            }
            .alert("训练记录", isPresented: Binding(get: { store.errorMessage != nil }, set: { _ in store.errorMessage = nil })) {
                Button("好", role: .cancel) {}
            } message: { Text(store.errorMessage ?? "") }
        }
    }

    private var history: [Workout] {
        #if DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("-demo") { return Self.example }
        #endif
        return store.workouts
    }

    #if DEBUG && targetEnvironment(simulator)
    // Opt-in screenshot data never enters the store or sync queue.
    static let example: [Workout] = {
        let calendar = Calendar.current
        let days = [0, 0, 0, 1, 2, 4, 6, 7, 8, 10, 11, 13, 17, 19, 23, 26, 31, 34]
        let counts = [20, 16, 12, 62, 30, 45, 72, 20, 14, 48, 60, 18, 32, 47, 60, 80, 20, 10]
        return days.enumerated().map { index, days in
            let day = calendar.date(byAdding: .day, value: -days, to: .now)!
            let start = calendar.date(bySettingHour: [18, 12, 8][index % 3], minute: [32, 16, 5][index % 3], second: 0, of: day)!
            let count = counts[index]
            return Workout(id: UUID(), startedAt: start, duration: Double(count * 4 + 16), count: count,
                           detected: index == 1 ? count - 1 : count, confidence: index == 1 ? 0.74 : 0.9)
        }
    }()
    #endif
}
