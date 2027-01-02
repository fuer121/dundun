import Combine
import Foundation
import WatchConnectivity

#if os(iOS)
enum WatchStatus: String {
    case connecting = "正在连接"
    case unpaired = "未配对手表"
    case needsInstall = "待安装手表端"
    case waiting = "等待手表同步"
    case connected = "手表已连接"
    case switching = "正在切换手表"
    case unavailable = "连接暂不可用"
    case unsupported = "仅本机可用"

    var installed: Bool { self == .waiting || self == .connected }
    var needsSetup: Bool { self == .unpaired || self == .needsInstall }
}
#endif

@MainActor
final class WorkoutStore: NSObject, ObservableObject {
    private typealias Archive = WorkoutArchive

    #if os(iOS)
    @Published private(set) var workouts: [Workout] = []
    @Published var accounts = AccountArchive()
    @Published var login: LoginSession?
    @Published var sessionVerified = false
    @Published var busy = false
    @Published var syncing = false
    @Published var accountMessage: String?
    @Published var backupMessage: String?
    var needsSync = false
    var dailyGoal: DailyGoal { accounts.active.dailyGoal }
    @Published private(set) var status: WatchStatus = .connecting
    #else
    @Published private(set) var archive = WorkoutArchive()
    @Published var ownership = Ownership()
    @Published private(set) var canTrain = false
    @Published private(set) var dailyGoal: DailyGoal
    func dailyProgress(on date: Date) -> DailyProgress {
        archive.dailyProgress(on: date, ownership: ownership, goal: dailyGoal)
    }
    #endif
    @Published var errorMessage: String?

    private let file: WorkoutArchiveFile = {
        #if os(iOS) && DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("-localAccounts") {
            return WorkoutArchiveFile(url: URL.applicationSupportDirectory.appending(path: "accounts-simulator.json"))
        }
        #endif
        return WorkoutArchiveFile(url: URL.applicationSupportDirectory.appending(path: "workouts.json"))
    }()
    private(set) var loaded = false
    private var settingsChangedAt: Date
    @Published private var healthChoices = (try? JSONDecoder().decode([String: HealthChoice].self,
        from: UserDefaults.standard.data(forKey: "healthChoices") ?? Data())) ?? [:]

    private var activeOwner: String {
        #if os(iOS)
        accounts.ownership.active
        #else
        ownership.active
        #endif
    }
    var healthChoice: HealthChoice? { healthChoices[activeOwner] }

    func setHealthEnabled(_ enabled: Bool) {
        guard !activeOwner.isEmpty, activeOwner != "deleted" else { return }
        let date = max(.now, (healthChoice?.changedAt ?? .distantPast).addingTimeInterval(0.001))
        saveChoice(HealthChoice(owner: activeOwner, enabled: enabled, changedAt: date))
        #if os(iOS)
        notifyWatch()
        #else
        syncChoiceToPhone()
        #endif
    }

    private func saveChoice(_ choice: HealthChoice) {
        healthChoices[choice.owner] = choice
        UserDefaults.standard.set(try? JSONEncoder().encode(healthChoices), forKey: "healthChoices")
    }

    // Preferences travel only via the paired device's settings channel, never via a workout or /sync.
    private func receiveChoice(_ packet: [String: Any]) {
        guard let choice = HealthChoice.received(packet["healthChoice"] as? Data, for: activeOwner,
                                               replacing: healthChoice) else { return }
        saveChoice(choice)
        #if os(iOS)
        notifyWatch()
        #endif
    }

    override init() {
        #if os(iOS)
        settingsChangedAt = .now
        #else
        let defaults = UserDefaults.standard
        settingsChangedAt = defaults.object(forKey: "settingsChangedAt") as? Date ?? .distantPast
        dailyGoal = DailyGoal.validated(sets: defaults.integer(forKey: "goalSets"),
                                        repsPerSet: defaults.integer(forKey: "repsPerSet")) ?? .standard
        #endif
        super.init()
        refresh()
    }

    #if os(iOS)
    @discardableResult
    func commit(_ next: AccountArchive) -> Bool {
        guard loaded, persist(Archive(accounts: next)) else { return false }
        let ownershipChanged = accounts.watchOwnership != next.watchOwnership
        let accessChanged = accounts.hasCompletedProfile != next.hasCompletedProfile
        let targetChanged = dailyGoal != next.active.dailyGoal
        if next.profiles[activeOwner] == nil, healthChoices.removeValue(forKey: activeOwner) != nil {
            UserDefaults.standard.set(try? JSONEncoder().encode(healthChoices), forKey: "healthChoices")
        }
        accounts = next
        workouts = next.active.workouts
        if ownershipChanged || targetChanged || accessChanged {
            settingsChangedAt = max(.now, settingsChangedAt.addingTimeInterval(0.001))
            notifyWatch()
        }
        return true
    }

    private func notifyWatch() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        syncSettings(to: session, immediately: true)
    }

    private func syncSettings(to session: WCSession, immediately: Bool) {
        // The latest context survives disconnection. A live message avoids waiting for background delivery.
        var packet: [String: Any] = [
            "ownership": (try? JSONEncoder().encode(accounts.watchOwnership)) ?? Data(),
            "canTrain": accounts.hasCompletedProfile,
            "settingsChangedAt": settingsChangedAt,
            "goalSets": dailyGoal.sets, "repsPerSet": dailyGoal.repsPerSet
        ]
        let choice = healthChoice?.packetData
        packet["healthChoice"] = choice
        if session.applicationContext["settingsChangedAt"] as? Date != settingsChangedAt
            || session.applicationContext["healthChoice"] as? Data != choice {
            // If activation changes during the update, the next refresh retries the unsent context.
            try? session.updateApplicationContext(packet)
        }
        if immediately && session.isReachable {
            session.sendMessage(packet, replyHandler: nil, errorHandler: nil)
        }
    }
    #else
    private func syncChoiceToPhone() {
        guard WCSession.isSupported(), let data = healthChoice?.packetData else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.applicationContext["healthChoice"] as? Data != data else { return }
        let packet = ["healthChoice": data]
        try? session.updateApplicationContext(packet)
        if session.isReachable { session.sendMessage(packet, replyHandler: nil, errorHandler: nil) }
    }

    private func receiveSettings(_ packet: [String: Any]) {
        // Messages and context updates can arrive out of order, including after relaunch.
        guard let date = packet["settingsChangedAt"] as? Date, date >= settingsChangedAt else { return }
        // Choice revisions are independent of goal and login changes.
        if date == settingsChangedAt {
            receiveChoice(packet)
            syncChoiceToPhone()
            return
        }
        let defaults = UserDefaults.standard
        guard let data = packet["ownership"] as? Data,
              let settings = WatchSettings(ownership: data, sets: packet["goalSets"] as? Int,
                                           repsPerSet: packet["repsPerSet"] as? Int,
                                           canTrain: packet["canTrain"] as? Bool) else {
            // Hide the previous account until a complete update arrives. Allow
            // another delivery of the same revision to recover.
            canTrain = false
            defaults.set(false, forKey: "canTrain")
            return
        }
        ownership = settings.ownership
        dailyGoal = settings.goal
        canTrain = settings.canTrain
        settingsChangedAt = date
        defaults.set(data, forKey: "ownership")
        defaults.set(dailyGoal.sets, forKey: "goalSets")
        defaults.set(dailyGoal.repsPerSet, forKey: "repsPerSet")
        defaults.set(canTrain, forKey: "canTrain")
        defaults.set(date, forKey: "settingsChangedAt")
        receiveChoice(packet)
        syncChoiceToPhone()
    }

    func handleBackgroundDelivery() async {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.activationState != .activated { refresh() }
        // Let pending delegate callbacks commit receipts before watchOS suspends us.
        for _ in 0..<40 {
            do { try await Task.sleep(for: .milliseconds(100)) }
            catch { return }
            if session.activationState == .activated && !session.hasContentPending { return }
        }
    }
    #endif

    func refresh() {
        if !loaded { load() }
        guard WCSession.isSupported() else {
            #if os(iOS)
            status = .unsupported
            #endif
            return
        }
        let session = WCSession.default
        if session.activationState == .notActivated {
            session.delegate = self
            session.activate()
            return
        }
        guard session.activationState == .activated else { return }
        #if os(iOS)
        if !session.isPaired {
            status = .unpaired
        } else if !session.isWatchAppInstalled {
            status = .needsInstall
        } else {
            receiveChoice(session.receivedApplicationContext)
            syncSettings(to: session, immediately: status != .connected)
            status = session.isReachable ? .connected : .waiting
        }
        #else
        receiveSettings(session.receivedApplicationContext)
        syncChoiceToPhone()
        for workout in archive.workouts where archive.pending.contains(workout.id) {
            do {
                let delivery = WorkoutDelivery(workout, identity: archive.identities?[workout.id])
                send(try delivery.packet())
            } catch {
                errorMessage = "已存手表，暂时无法传到手机。"
            }
        }
        #endif
    }

    #if os(iOS)
    private func receive(_ delivery: WorkoutDelivery) {
        if !loaded { load() }
        guard loaded else { return }
        let result = delivery.deliver(to: accounts, commit: commit)
        if result.shouldAcknowledge {
            send(["id": delivery.workout.id.uuidString, "saved": true])
        }
        if result.shouldStartBackup(for: accounts.ownership.active) { syncAccount() }
    }
    #else
    @discardableResult
    func save(_ workout: Workout, identity: Ownership.Change, health: HealthWrite? = nil,
              pauses: [DateInterval]) -> WatchSaveResult {
        guard workout.isValid else {
            errorMessage = "训练数据无效，请检查次数和时长。"
            return .failed
        }
        if !loaded { load() }
        guard loaded, identity.owner == ownership.active, canTrain else { return .failed }
        let result = archive.saveForDelivery(workout, identity: identity, health: health, pauses: pauses, commit: persist)
        if result != .failed { refresh() }
        return result
    }

    func resolveHealth(_ ids: Set<UUID>, as outcome: HealthWrite) {
        guard loaded else { return }
        if !archive.resolveHealth(ids, as: outcome, commit: persist) {
            errorMessage = "蹲蹲已保存，暂时无法更新健康写入状态。"
        }
    }
    #endif

    private func load() {
        do {
            let archive = try file.read()
            #if os(iOS)
            var next = archive.accounts ?? AccountArchive(profiles: ["": TrainingProfile(
                workouts: archive.workouts, goal: UserDefaults.standard.object(forKey: "goal") as? Int ?? 60)])
            login = AccountAPI.endpoint == nil ? nil : try SessionVault.read()
            next.ownership.select(login?.id ?? "")
            loaded = true
            if archive.accounts?.ownership == next.ownership {
                accounts = next
                workouts = next.active.workouts
            } else if !commit(next) {
                loaded = false
                login = nil
            }
            #else
            if let data = UserDefaults.standard.data(forKey: "ownership") {
                ownership = (try? JSONDecoder().decode(Ownership.self, from: data)) ?? Ownership()
                canTrain = !ownership.active.isEmpty && UserDefaults.standard.bool(forKey: "canTrain")
            }
            self.archive = archive
            loaded = true
            #endif
        } catch {
            errorMessage = "暂时无法读取训练记录，请稍后重试。"
        }
    }

    // Commit the workout and its delivery state together, including after an app restart.
    private func persist(_ archive: Archive) -> Bool {
        do {
            try file.write(archive)
            #if os(watchOS)
            self.archive = archive
            #endif
            return true
        } catch {
            errorMessage = "无法写入训练记录，请检查剩余空间后重试。"
            return false
        }
    }

    private func send(_ packet: [String: Any]) {
        let session = WCSession.default
        guard session.activationState == .activated, let key = packet["id"] as? String else { return }
        #if !targetEnvironment(simulator)
        if !session.outstandingUserInfoTransfers.contains(where: { $0.userInfo["id"] as? String == key }) {
            session.transferUserInfo(packet)
        }
        #endif
        if session.isReachable {
            session.sendMessage(packet, replyHandler: nil, errorHandler: nil)
        }
    }

    nonisolated private func receive(_ packet: [String: Any]) {
        #if os(iOS)
        if packet["healthChoice"] != nil { Task { @MainActor in receiveChoice(packet) } }
        guard let delivery = WorkoutDelivery(packet: packet) else { return }
        Task { @MainActor in receive(delivery) }
        #else
        guard packet["saved"] as? Bool == true,
              let key = packet["id"] as? String, let id = UUID(uuidString: key) else { return }
        Task { @MainActor in
            guard loaded else { return }
            archive.acknowledge(id, commit: persist)
        }
        #endif
    }
}

extension WorkoutStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if activationState == .activated { refresh() }
            #if os(iOS)
            if activationState != .activated { status = .unavailable }
            #endif
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        receive(userInfo)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        #if os(watchOS)
        if message["settingsChangedAt"] != nil {
            Task { @MainActor in receiveSettings(message) }
            return
        }
        #endif
        receive(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        #if os(watchOS)
        Task { @MainActor in receiveSettings(applicationContext) }
        #else
        Task { @MainActor in receiveChoice(applicationContext) }
        #endif
    }

    #if os(iOS)
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in refresh() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in status = .switching }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif
}
