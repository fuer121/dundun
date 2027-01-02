import Combine
import CoreMotion
import HealthKit
import WatchKit

@MainActor
final class WorkoutController: NSObject, ObservableObject {
    enum Stage { case home, preparing, calibration, calibrated, training, paused, review }
    let store: WorkoutStore
    @Published private(set) var stage: Stage = .home
    @Published private(set) var progress = 0
    @Published private(set) var count = 0
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var isDown = false
    @Published private(set) var motionStatus = ""
    @Published private(set) var lastIssue: String?
    @Published private(set) var hint = ""
    @Published var celebration: DailyProgress.Completion?
    @Published var errorMessage: String?
    @Published private var latestReadings: WatchWorkoutReadings?
    @Published private(set) var result: WatchWorkoutResult?
    var readings: WatchWorkoutReadings? {
        guard canReview, capture?.isEnabled(in: store) == true else { return nil }
        return latestReadings
    }

    func dismissResult(_ id: UUID) {
        if result?.id == id { result = nil }
    }

    private let health = HKHealthStore()
    private let motion = CMMotionManager()
    private var workout: HKWorkoutSession?
    private var capture: HealthWorkout?
    private var detector = MotionDetector()
    private let profileStore = MotionProfileStore()
    @Published private var profile: MotionProfile?
    @Published private(set) var profileUnavailable = false
    private(set) var context: WorkoutContext?
    private var accessObserver: AnyCancellable?
    private var timing: WorkoutTiming?
    private var lastFrame: TimeInterval = 0
    private var identifier = UUID()
    private var timer: Task<Void, Never>?
    #if DEBUG && targetEnvironment(simulator)
    private var simulatedMotion: Task<Void, Never>?
    #endif
    private var generation = 0
    private var sawFrame = false
    private var sawReady = false
    private var sawMovement = false
    private var rejections: [String: Int] = [:]
    private var detected = 0
    private var score = 0.0
    // Count rest even when the display sleeps. Never use a timer tick count as duration.
    private let clockOrigin = ContinuousClock.now
    private var uptime: TimeInterval { clockOrigin.duration(to: .now) / .seconds(1) }
    var hasProfile: Bool { profile != nil }
    var confidence: Double? { detected == 0 ? nil : score / Double(detected) }
    var canReview: Bool {
        context?.canReview(ownership: store.ownership, canTrain: store.canTrain) == true
    }

    #if DEBUG
    private struct Trace: Encodable {
        let profile: MotionProfile?
        var frames: [MotionSample] = []
        var detected = 0
    }
    private var trace: Trace?
    private var traceStart: Double?
    private let traceFiles = ["squat-replay.json", "squat-replay-2.json", "squat-replay-3.json"]
        .map { URL.cachesDirectory.appending(path: $0) }
    @Published private(set) var traceSaved = false
    var canSaveTrace: Bool { trace?.frames.isEmpty == false }
    private var savedTraceFiles: [URL] { traceFiles.filter { FileManager.default.fileExists(atPath: $0.path) } }
    var traceFileCount: Int { savedTraceFiles.count }

    func saveTrace() {
        guard stage == .review, !traceSaved, let trace, !trace.frames.isEmpty else { return }
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: URL.cachesDirectory, withIntermediateDirectories: true)
            // Finish encoding and writing before moving or retiring any saved replay.
            let pending = URL.cachesDirectory.appending(path: "squat-replay.pending")
            defer { try? manager.removeItem(at: pending) }
            try JSONEncoder().encode(trace).write(to: pending, options: [.atomic, .completeFileProtection])
            let saved = savedTraceFiles
            if saved.count == traceFiles.count, let oldest = saved.last {
                try manager.removeItem(at: oldest)
            }
            // Cache eviction can leave holes. Keep the two newest survivors in order.
            for (source, destination) in zip(saved, traceFiles.dropFirst()).reversed() where source != destination {
                try manager.moveItem(at: source, to: destination)
            }
            try manager.moveItem(at: pending, to: traceFiles[0])
            traceSaved = true
        } catch { errorMessage = "本地回放保存失败，请检查手表剩余空间。" }
    }

    func deleteTraces() {
        do {
            for file in savedTraceFiles { try FileManager.default.removeItem(at: file) }
            traceSaved = false
        } catch { errorMessage = "未能删除回放，请重试。" }
    }
    #endif

    var reviewHint: String? {
        guard detected == 0 else { return lastIssue.map { "最近未计入：\($0)" } }
        if !sawFrame { return "未收到动作信号，请检查运动权限" }
        if let mostFrequent = rejections.max(by: { $0.value < $1.value }) {
            return "捕捉到动作但未计入：\(mostFrequent.key)"
        }
        if sawMovement { return "已检测到起步，未确认完整起身" }
        return sawReady ? "已就绪，未捕捉到下蹲" : "未能站稳就绪，请先将双手贴胸"
    }

    init(store: WorkoutStore) {
        self.store = store
        super.init()
        accessObserver = store.$ownership.combineLatest(store.$canTrain).sink { [weak self] ownership, allowed in
            guard let self else { return }
            if let result = self.result, !allowed || result.owner != ownership.active {
                self.result = nil
            }
            guard let context = self.context,
                  !context.canReview(ownership: ownership, canTrain: allowed) else { return }
            self.latestReadings = nil
            // Stop capture even if the view is inactive. Only the original account can review.
            self.finish()
        }
        refreshProfile()
    }

    func reconcileHealth() async {
        await HealthWorkout.reconcile(health: health, store: store)
    }

    func refreshProfile() {
        guard stage == .home, profile == nil else { return }
        do {
            profile = try profileStore.load()
            profileUnavailable = false
        } catch {
            profileUnavailable = true
        }
    }

    func calibrate() { prepare(calibrating: true) }
    func start() { prepare(calibrating: !hasProfile) }

    private func prepare(calibrating: Bool) {
        guard store.canTrain, stage == .home || stage == .calibrated else { return }
        stage = .preparing
        result = nil
        identifier = UUID()
        #if DEBUG && targetEnvironment(simulator)
        begin(calibrating: calibrating)
        #else
        let ticket = identifier
        let identity = store.ownership.changes.last
        let choice = calibrating || store.healthChoice?.enabled != true ? nil : store.healthChoice
        guard HKHealthStore.isHealthDataAvailable(), motion.isDeviceMotionAvailable else {
            fail("未找到可用的体能训练或动作传感器。")
            return
        }
        Task {
            do {
                let type = HKObjectType.workoutType()
                if choice != nil {
                    // Existing workout access does not imply consent to the new reads. Optional reads
                    // must not block a user who already has permission to run a session.
                    try? await health.requestAuthorization(toShare: [type], read: HealthWorkout.readTypes)
                } else if health.authorizationStatus(for: type) == .notDetermined {
                    try await health.requestAuthorization(toShare: [type], read: [])
                }
                guard ticket == identifier, stage == .preparing else { return }
                guard store.canTrain, store.ownership.changes.last == identity else { discard(); return }
                guard health.authorizationStatus(for: type) == .sharingAuthorized else {
                    fail("校准和垂腕计数需要「体能训练」权限。请在「健康」中允许蹲蹲写入体能训练。按场保存可单独关闭。")
                    return
                }
                let config = HKWorkoutConfiguration()
                config.activityType = .functionalStrengthTraining
                config.locationType = .unknown
                let session = try HKWorkoutSession(healthStore: health, configuration: config)
                session.delegate = self
                workout = session
                begin(calibrating: calibrating, choice: choice)
            } catch {
                if ticket == identifier { fail("无法开始体能训练，请检查健康授权或结束其他训练。") }
            }
        }
        #endif
    }

    private func begin(calibrating: Bool, choice: HealthChoice? = nil) {
        let start = Date.now
        let origin = uptime
        if !calibrating {
            context = WorkoutContext(id: identifier, startedAt: start, ownership: store.ownership,
                                     goal: store.dailyGoal, archive: store.archive)
            guard let context else { fail("请先连接手机核对账户和时间。"); return }
            if let choice, let workout, choice.permitsWrite(for: context.identity, current: store.healthChoice,
                authorized: health.authorizationStatus(for: .workoutType()) == .sharingAuthorized) {
                capture = HealthWorkout(health: health, session: workout, context: context, choice: choice)
                capture?.onReadings = { [weak self] source, snapshot in
                    guard let self, self.stage == .training, self.capture === source,
                          self.context?.id == snapshot.workoutID, self.canReview,
                          source.isEnabled(in: self.store), self.latestReadings != snapshot else { return }
                    self.latestReadings = snapshot
                }
            }
            timing = WorkoutTiming(start: start, uptime: origin)
        }
        workout?.startActivity(with: start)
        count = 0
        detected = 0
        score = 0
        progress = 0
        lastIssue = nil
        sawFrame = false
        sawReady = false
        sawMovement = false
        rejections.removeAll()
        elapsed = 0
        stage = calibrating ? .calibration : .training
        sample()
        // One clock per session. Only motion sampling restarts after a pause.
        timer = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func sample() {
        detector = MotionDetector(profile: stage == .calibration ? nil : profile)
        #if DEBUG
        // Each start or resume (including a system resume) creates a fresh detector.
        trace = stage == .training ? Trace(profile: profile) : nil
        traceStart = nil
        traceSaved = false
        #endif
        motionStatus = "等待传感器"
        hint = "双手贴胸，起身后稍停"
        let ticket = generation
        lastFrame = uptime
        #if DEBUG && targetEnvironment(simulator)
        simulatedMotion = Task {
            var frame = 0
            while !Task.isCancelled, generation == ticket {
                let i = frame % 140
                let z = i < 40 ? 0 : 0.181 * cos((Double(i - 40) + 0.5) * .pi / 50)
                consume(.fromWatch(timestamp: Double(frame) / 50, userAcceleration: SIMD3(0, 0, z),
                                   gravity: SIMD3(0, 0, -1), rotationRate: .zero))
                frame += 1
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
        #else
        motion.deviceMotionUpdateInterval = 1.0 / 50
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
            MainActor.assumeIsolated {
                guard let self, self.generation == ticket else { return }
                guard let data, error == nil else {
                    self.fail("无法读取动作，请检查运动与健身权限。")
                    return
                }
                let a = data.userAcceleration, g = data.gravity, r = data.rotationRate
                self.consume(.fromWatch(timestamp: data.timestamp, userAcceleration: SIMD3(a.x, a.y, a.z),
                                        gravity: SIMD3(g.x, g.y, g.z), rotationRate: SIMD3(r.x, r.y, r.z)))
            }
        }
        #endif
    }

    private func tick() {
        let now = uptime
        if (stage == .training || stage == .calibration), now - lastFrame > 5 {
            fail("动作信号中断，请检查运动与健身权限。")
        } else if stage == .training || stage == .paused {
            elapsed = timing?.elapsed(at: now) ?? 0
        }
    }

    private func consume(_ frame: MotionSample) {
        guard stage == .training || stage == .calibration else { return }
        lastFrame = uptime
        let event = detector.ingest(frame)
        #if DEBUG
        // One bounded segment in memory only. Persist solely on explicit request.
        if trace != nil && frame.timestamp.isFinite {
            if traceStart == nil { traceStart = frame.timestamp }
            if let traceStart, frame.timestamp - traceStart <= 120, (trace?.frames.count ?? 0) < 7200 {
                trace?.frames.append(MotionSample(timestamp: frame.timestamp - traceStart, vertical: frame.vertical,
                                                 lateral: frame.lateral, rotation: frame.rotation))
                if case .rep = event { trace?.detected += 1 }
            }
        }
        #endif
        sawFrame = true
        sawReady = sawReady || detector.canStart
        sawMovement = sawMovement || detector.tracking
        if detector.isDown != isDown { isDown = detector.isDown }
        let status = detector.tracking ? "动作中" : detector.canStart ? "可以下蹲" : "请站稳"
        if motionStatus != status { motionStatus = status }
        guard let event else { return }
        progress = detector.progress
        switch event {
        case .calibrated(let newProfile):
            stop()
            do {
                try profileStore.save(newProfile)
                profile = newProfile
                profileUnavailable = false
                stage = .calibrated
                WKInterfaceDevice.current().play(.success)
            } catch { fail("校准保存失败，请重试。") }
        case .rep(let confidence):
            if stage == .training {
                detected += 1
                count = detected
                score += confidence
                celebration = context?.progress(current: count).completion
                WKInterfaceDevice.current().play(celebration == nil ? .click : .success)
            } else {
                hint = "已记录，再做 \(3 - progress) 次"
                WKInterfaceDevice.current().play(.directionUp)
            }
        case .rejected(let reason):
            rejections[reason, default: 0] += 1
            lastIssue = reason
            hint = reason
        }
    }

    func pause() {
        guard stage == .training else { return }
        pauseCapture()
        workout?.pause()
    }

    private func pauseCapture() {
        timing?.pause(at: uptime)
        elapsed = timing?.elapsed(at: uptime) ?? 0
        stopSampling()
        stage = .paused
    }

    func resume() {
        guard stage == .paused, canReview else { return }
        workout?.resume()
        resumeCapture()
    }

    private func resumeCapture() {
        timing?.resume(at: uptime)
        stage = .training
        sample()
    }

    func finish() {
        guard stage == .training || stage == .paused else { return }
        timing?.finish(at: uptime)
        if let capture, let timing {
            capture.end(timing)
            workout = nil // The builder now owns the session through endCollection.
        }
        elapsed = timing?.elapsed(at: uptime) ?? 0
        stop()
        stage = .review
    }

    func adjust(_ delta: Int) {
        guard stage == .review, canReview else { return }
        count = min(99_999, max(0, count + delta))
    }

    func save() {
        guard stage == .review, let context, let timing, canReview, count > 0 else { return }
        let record = context.record(count: count, detected: detected, confidence: confidence, duration: elapsed)
        let requested = capture?.isEnabled(in: store) == true
        switch store.save(record, identity: context.identity, health: requested ? .unconfirmed : nil,
                          pauses: timing.pauses) {
        case .failed: return // Keep the ended builder for a local retry or explicit discard.
        case .inserted:
            result = WatchWorkoutResult(context: context, record: record, readings: readings)
            if requested { capture?.commit(health: health, store: store) }
            else { capture?.discard() }
        case .duplicate: capture?.discard()
        }
        reset()
    }

    func discard() {
        capture?.discard()
        reset()
    }

    private func reset() {
        #if DEBUG
        trace = nil
        #endif
        identifier = UUID()
        context = nil
        latestReadings = nil
        capture = nil
        timing = nil
        stop()
        stage = .home
    }

    private func stopSampling() {
        celebration = nil
        generation += 1
        motion.stopDeviceMotionUpdates()
        #if DEBUG && targetEnvironment(simulator)
        simulatedMotion?.cancel()
        simulatedMotion = nil
        #endif
        isDown = false
    }

    private func stop() {
        timer?.cancel()
        timer = nil
        stopSampling()
        workout?.end()
        workout = nil
    }

    private func fail(_ message: String) {
        if stage == .training || stage == .paused { finish() } else { discard() }
        errorMessage = message
    }
}

extension WorkoutController: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ session: HKWorkoutSession, didChangeTo state: HKWorkoutSessionState,
                                    from oldState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            guard session === workout else { return }
            if state == .ended || state == .stopped { fail("体能训练已被系统中断。") }
            if state == .paused, stage == .training { pauseCapture() }
            if state == .paused, stage == .calibration { fail("校准被中断，请重新开始。") }
            if state == .running, oldState == .paused, stage == .paused {
                resumeCapture()
            }
        }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            if session === workout { fail("体能训练暂不可用，请检查授权或结束其他训练。") }
        }
    }
}
