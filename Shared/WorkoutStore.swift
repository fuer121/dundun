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
    @Published var syncStatus = "等待备份"
    var needsSync = false
    var dailyGoal: DailyGoal { accounts.active.dailyGoal }
    @Published private(set) var status: WatchStatus = .connecting
    #else
    @Published private(set) var archive = WorkoutArchive()
    @Published private(set) var status = "正在连接"
    @Published var ownership = Ownership()
    @Published private(set) var canTrain = false
    @Published private(set) var dailyGoal: DailyGoal
    func dailyProgress() -> DailyProgress {
        archive.dailyProgress(on: .now, ownership: ownership, goal: dailyGoal)
    }
    #endif
    @Published var errorMessage: String?

    private let file: URL = {
        #if os(iOS) && DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("-localAccounts") {
            return URL.applicationSupportDirectory.appending(path: "accounts-simulator.json")
        }
        #endif
        return URL.applicationSupportDirectory.appending(path: "workouts.json")
    }()
    private(set) var loaded = false
    private var settingsChangedAt: Date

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
        let switched = accounts.ownership != next.ownership
        let accessChanged = accounts.hasCompletedProfile != next.hasCompletedProfile
        let targetChanged = dailyGoal != next.active.dailyGoal
        accounts = next
        workouts = next.active.workouts
        if switched || targetChanged || accessChanged {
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
        let packet: [String: Any] = [
            "ownership": (try? JSONEncoder().encode(accounts.ownership)) ?? Data(),
            "canTrain": accounts.hasCompletedProfile,
            "settingsChangedAt": settingsChangedAt,
            "goalSets": dailyGoal.sets, "repsPerSet": dailyGoal.repsPerSet
        ]
        if session.applicationContext["settingsChangedAt"] as? Date != settingsChangedAt {
            // If activation changes during the update, the next refresh retries the unsent context.
            try? session.updateApplicationContext(packet)
        }
        if immediately && session.isReachable {
            session.sendMessage(packet, replyHandler: nil, errorHandler: nil)
        }
    }
    #else
    private func receiveSettings(_ packet: [String: Any]) {
        // Messages and context updates can arrive out of order, including after relaunch.
        guard let date = packet["settingsChangedAt"] as? Date, date > settingsChangedAt else { return }
        if let data = packet["ownership"] as? Data, let timeline = try? JSONDecoder().decode(Ownership.self, from: data) {
            ownership = timeline
            UserDefaults.standard.set(data, forKey: "ownership")
            canTrain = !timeline.active.isEmpty && packet["canTrain"] as? Bool == true
            UserDefaults.standard.set(canTrain, forKey: "canTrain")
        }
        if let sets = packet["goalSets"] as? Int, let reps = packet["repsPerSet"] as? Int,
           let goal = DailyGoal.validated(sets: sets, repsPerSet: reps) {
            dailyGoal = goal
            UserDefaults.standard.set(sets, forKey: "goalSets")
            UserDefaults.standard.set(reps, forKey: "repsPerSet")
        }
        settingsChangedAt = date
        UserDefaults.standard.set(date, forKey: "settingsChangedAt")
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
            #else
            status = "仅本机可用"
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
            syncSettings(to: session, immediately: status != .connected)
            status = session.isReachable ? .connected : .waiting
        }
        #else
        receiveSettings(session.receivedApplicationContext)
        status = archive.pending.isEmpty ? (archive.workouts.isEmpty ? "同步已就绪" : "已同步") : "\(archive.pending.count) 条待同步"
        for workout in archive.workouts where archive.pending.contains(workout.id) {
            do {
                var packet = ["workout": try JSONEncoder().encode(workout)]
                if let identity = archive.identities?[workout.id] {
                    packet["identity"] = try JSONEncoder().encode(identity)
                }
                send(packet, id: workout.id)
            } catch {
                errorMessage = "已在手表保存，暂时无法同步。"
            }
        }
        #endif
    }

    @discardableResult
    func save(_ workout: Workout, identity: Ownership.Change? = nil) -> Bool {
        guard workout.isValid else {
            errorMessage = "训练数据无效，请检查次数和时长。"
            return false
        }
        if !loaded { load() }
        guard loaded else { return false }
        #if os(iOS)
        var next = accounts
        guard next.receive(workout, identity: identity), commit(next) else { return false }
        syncAccount()
        return true
        #else
        guard let identity, identity.owner == ownership.active, canTrain else { return false }
        if let existing = archive.workouts.first(where: { $0.id == workout.id }) {
            return existing == workout
        }
        var archive = self.archive
        if archive.identities == nil { archive.identities = [:] }
        archive.identities?[workout.id] = identity
        archive.workouts.append(workout)
        archive.workouts.sort { $0.startedAt > $1.startedAt }
        archive.pending.insert(workout.id)
        guard persist(archive) else { return false }
        refresh()
        return true
        #endif
    }

    private func load() {
        do {
            let archive: Archive
            do { archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file)) }
            catch CocoaError.fileReadNoSuchFile { archive = Archive() }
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
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(archive).write(to: file, options: .atomic)
            #if os(watchOS)
            self.archive = archive
            #endif
            return true
        } catch {
            errorMessage = "无法写入训练记录，请检查剩余空间后重试。"
            return false
        }
    }

    private func send(_ payload: [String: Any], id: UUID) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        var packet = payload
        packet["id"] = id.uuidString
        #if !targetEnvironment(simulator)
        if !session.outstandingUserInfoTransfers.contains(where: { $0.userInfo["id"] as? String == id.uuidString }) {
            session.transferUserInfo(packet)
        }
        #endif
        if session.isReachable {
            session.sendMessage(packet, replyHandler: nil, errorHandler: nil)
        }
    }

    nonisolated private func receive(_ packet: [String: Any]) {
        guard let key = packet["id"] as? String, let id = UUID(uuidString: key) else { return }
        #if os(iOS)
        guard let data = packet["workout"] as? Data,
              let workout = try? JSONDecoder().decode(Workout.self, from: data),
              workout.id == id else { return }
        let identity: Ownership.Change?
        if let raw = packet["identity"] {
            guard let data = raw as? Data,
                  let decoded = try? JSONDecoder().decode(Ownership.Change.self, from: data) else { return }
            identity = decoded
        } else { identity = nil } // Existing watches send only the workout.
        Task { @MainActor in
            // Resend the receipt on a duplicate in case the previous receipt was lost.
            if save(workout, identity: identity) { send(["saved": true], id: id) }
        }
        #else
        guard packet["saved"] as? Bool == true else { return }
        Task { @MainActor in
            guard loaded, archive.pending.contains(id) else { return }
            var next = archive
            next.pending.remove(id)
            if persist(next) { status = next.pending.isEmpty ? "已同步" : "\(next.pending.count) 条待同步" }
        }
        #endif
    }
}

extension WorkoutStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if activationState == .activated { refresh() }
            else {
                #if os(iOS)
                status = .unavailable
                #else
                status = "连接暂不可用"
                #endif
            }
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

    #if os(watchOS)
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in receiveSettings(applicationContext) }
    }
    #else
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
