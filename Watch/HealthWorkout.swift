import HealthKit

/// One live builder for one opted-in formal session. Nothing here is reconstructed from phone history.
@MainActor
final class HealthWorkout: NSObject, HKWorkoutSessionDelegate {
    private static let readings: Set<HKQuantityType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
    static var readTypes: Set<HKObjectType> { Set<HKObjectType>(readings).union([HKObjectType.workoutType()]) }
    private let session: HKWorkoutSession
    private var waitingForStop: CheckedContinuation<Void, Never>?
    private let builder: HKLiveWorkoutBuilder
    private let choice: HealthChoice
    private let context: WorkoutContext
    private let started: Task<Void, Error>
    private var ended: Task<Void, Error>?
    var onReadings: ((HealthWorkout, WatchWorkoutReadings) -> Void)?

    init(health: HKHealthStore, session: HKWorkoutSession, context: WorkoutContext, choice: HealthChoice) {
        self.session = session
        self.choice = choice
        self.context = context
        let builder = session.associatedWorkoutBuilder()
        self.builder = builder
        // Session pauses control collection. Builder pause/resume events would subtract rest
        // from the saved duration, so record our rest intervals as tagged segments instead.
        builder.shouldCollectWorkoutEvents = false
        let source = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: session.workoutConfiguration)
        for type in source.typesToCollect.subtracting(Self.readings) { source.disableCollection(for: type) }
        for type in Self.readings.subtracting(source.typesToCollect) { source.enableCollection(for: type, predicate: nil) }
        builder.dataSource = source
        started = Task { try await builder.beginCollection(at: context.startedAt) }
        super.init()
        // The collection task inherits MainActor and cannot start until init returns.
        builder.delegate = self
    }

    /// End collection when entering review. This does not save an HKWorkout.
    func end(_ timing: WorkoutTiming) {
        guard ended == nil, let end = timing.end else { return }
        onReadings = nil
        builder.delegate = nil
        session.delegate = self
        ended = Task {
            defer { session.end() }
            // The session must stop delivering sensor data before ending collection. Do not keep
            // the session active while the user reviews the count or switches back to their account.
            if session.state == .running || session.state == .paused {
                await withCheckedContinuation { continuation in
                    waitingForStop = continuation
                    session.stopActivity(with: end)
                    Task { [weak self] in
                        try? await Task.sleep(for: .seconds(5))
                        self?.resumeAfterStop() // A lost delegate callback must not strand a session.
                    }
                }
            }
            try await started.value
            let events = timing.pauses.map { interval in
                HKWorkoutEvent(type: .segment, dateInterval: interval, metadata: [HealthWrite.restSegmentKey: 1])
            }
            if !events.isEmpty { try await builder.addWorkoutEvents(events) }
            try await builder.addMetadata([HKMetadataKeySyncIdentifier: HealthWrite.syncIdentifier(context.id),
                                           HKMetadataKeySyncVersion: 1,
                                           HealthWrite.pauseCountKey: events.count])
            try await builder.endCollection(at: end)
        }
    }

    private func resumeAfterStop() {
        waitingForStop?.resume()
        waitingForStop = nil
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo state: HKWorkoutSessionState,
                                    from previousState: HKWorkoutSessionState, date: Date) {
        if state == .stopped || state == .ended { Task { @MainActor in resumeAfterStop() } }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in resumeAfterStop() }
    }

    func discard() {
        Task { [builder, operation = ended ?? started] in
            _ = await operation.result
            builder.discardWorkout()
        }
    }

    func isEnabled(in store: WorkoutStore) -> Bool {
        store.healthChoice == choice && store.canTrain && store.ownership.active == context.identity.owner
    }

    /// Called only by the first successful local commit, after the journal entry is durable.
    func commit(health: HKHealthStore, store: WorkoutStore) {
        Task {
            let id = context.id
            guard let ended, case .success = await ended.result,
                  store.canTrain, store.ownership.active == context.identity.owner,
                  choice.permitsWrite(for: context.identity, current: store.healthChoice,
                                      authorized: health.authorizationStatus(for: .workoutType()) == .sharingAuthorized) else {
                builder.discardWorkout()
                store.resolveHealth([id], as: .failed)
                return
            }
            do {
                // A locked device can return nil without an error after a successful save.
                _ = try await builder.finishWorkout()
                store.resolveHealth([id], as: .saved)
            } catch let error as HKError where error.code == .errorAuthorizationDenied
                    || error.code == .errorAuthorizationNotDetermined || error.code == .errorHealthDataRestricted {
                store.resolveHealth([id], as: .failed)
            } catch {
                // Never call finish again. A future foreground lookup may prove that the write landed.
                await Self.reconcile(health: health, store: store)
            }
        }
    }

    static func reconcile(health: HKHealthStore, store: WorkoutStore) async {
        guard store.canTrain, store.healthChoice?.enabled == true, HKHealthStore.isHealthDataAvailable(),
              health.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return }
        let owner = store.ownership.active
        let ids = store.archive.healthIDs(.unconfirmed, owner: owner)
        guard !ids.isEmpty else { return }
        let byKey = Dictionary(uniqueKeysWithValues: ids.map { (HealthWrite.syncIdentifier($0), $0) })
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: .default()),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: Array(byKey.keys))
        ])
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [])
        guard let workouts = try? await query.result(for: health) else { return }
        // Empty/partial results (including denied reads) are never proof of a missing write.
        let matched = workouts.compactMap { workout -> UUID? in
            guard let key = workout.metadata?[HKMetadataKeySyncIdentifier] as? String else { return nil }
            return byKey[key]
        }
        store.resolveHealth(Set(matched), as: .saved)
    }
}

extension HealthWorkout: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                                    didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor [weak self] in
            guard let self, let onReadings, ended == nil else { return }
            // Statistics are for this entire builder, even if only one type just changed.
            let heart = builder.statistics(for: HKQuantityType(.heartRate))
            let energy = builder.statistics(for: HKQuantityType(.activeEnergyBurned))
            let bpm = HKUnit.count().unitDivided(by: .minute())
            onReadings(self, WatchWorkoutReadings(workoutID: context.id,
                heartRate: heart?.mostRecentQuantity()?.doubleValue(for: bpm),
                activeKilocalories: energy?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                averageHeartRate: heart?.averageQuantity()?.doubleValue(for: bpm)))
        }
    }
}
