import Foundation

struct MotionSample: Codable {
    let timestamp: Double
    let vertical: Double // Upward user acceleration in g, excluding gravity.
    let lateral: Double // Magnitude perpendicular to gravity, in g.
    let rotation: Double // Angular speed, rad/s.

    static func fromWatch(timestamp: Double, userAcceleration a: SIMD3<Double>,
                          gravity g: SIMD3<Double>, rotationRate r: SIMD3<Double>) -> MotionSample {
        // Core Motion reports gravity + userAcceleration as the measured load.
        // Descending reduces that load, so the projection is already negative.
        let up = (a * g).sum() / sqrt((g * g).sum())
        let lateral = sqrt(max(0, (a * a).sum() - up * up))
        return MotionSample(timestamp: timestamp, vertical: up, lateral: lateral, rotation: sqrt((r * r).sum()))
    }
}

struct MotionProfile: Codable {
    let depth: Double
    let duration: Double

    func matches(_ other: MotionProfile) -> Bool {
        (0.60...1.65).contains(other.depth / depth) && (0.48...2.1).contains(other.duration / duration)
    }
}

// Keep the small calibration record independent of workout history and debug traces.
struct MotionProfileStore {
    var file = URL.applicationSupportDirectory.appending(path: "motion-profile.json")
    var defaults = UserDefaults.standard
    private let key = "motionProfile.v1"

    func load() throws -> MotionProfile? {
        do {
            return try decode(Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            guard let data = defaults.data(forKey: key) else { return nil }
            let previous = try decode(data)
            // A failed migration must not force the wearer to recalibrate.
            try? save(previous)
            return previous
        }
    }

    func save(_ profile: MotionProfile) throws {
        let data = try JSONEncoder().encode(profile)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        defaults.set(data, forKey: key)
    }

    private func decode(_ data: Data) throws -> MotionProfile {
        let value = try JSONDecoder().decode(MotionProfile.self, from: data)
        guard value.depth > 0, value.duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }
}

enum MotionEvent {
    case rep(confidence: Double)
    case calibrated(MotionProfile)
    case rejected(String)
}

struct MotionDetector {
    private enum Phase { case waiting, descending, rising, braking }
    private var phase = Phase.waiting
    private var profile: MotionProfile?
    private var examples: [MotionProfile] = []
    private var alternate: MotionProfile?
    private var lastTime: Double?
    private var still = 0.0
    private var verticalBias = 0.0
    private var ready = false
    private var settledOnce = false
    private var quickStartRemaining = 0.35
    private var lastSetupMotion: Double?
    private var filtered = 0.0
    private var samples: [MotionSample] = []
    private var onset = 0.0
    private var speed = 0.0
    private var topIndex: Int?

    var progress: Int { examples.count }
    var isDown: Bool { phase == .descending || phase == .rising }
    var canStart: Bool { phase == .waiting && ready }
    var tracking: Bool { phase != .waiting }

    init(profile: MotionProfile? = nil) {
        self.profile = profile
    }

    mutating func ingest(_ sample: MotionSample) -> MotionEvent? {
        let dt = sample.timestamp - (lastTime ?? sample.timestamp - 0.02)
        lastTime = sample.timestamp
        guard dt > 0, dt < 0.13, sample.timestamp.isFinite, sample.vertical.isFinite,
              sample.lateral.isFinite, sample.rotation.isFinite else {
            lastTime = nil
            settledOnce = false
            lastSetupMotion = nil
            return reset(reason: "信号中断，站稳再来")
        }
        // Moving the watch from the start button to the chest can look like a
        // shallow descent. Discard only that lead-in, never an established squat.
        let tentativeStart = phase == .descending && sample.timestamp - onset < 0.45 && abs(speed) < 0.4
        if sample.rotation > 2.5, phase == .waiting || tentativeStart,
           abs(sample.vertical) < 0.3, sample.lateral < 0.25 {
            lastSetupMotion = sample.timestamp
            if tentativeStart || sample.rotation >= 3.5 { return reset() }
            ready = false
        }
        // A brisk change of direction at the bottom can exceed 1 g for several
        // frames. Keep the measured impulse only when it builds smoothly during
        // a tracked rise. An isolated impact must not pass as a reversal.
        let smoothReversal = phase == .rising && dt <= 0.04 && filtered > 0.35
            && sample.vertical > 0 && sample.vertical < 1.6
            && abs(sample.vertical - (samples.last?.vertical ?? 0)) < 0.4
            && sample.lateral < 0.18 && sample.rotation < 1.5
        guard abs(sample.vertical) < 1.1 || smoothReversal else {
            lastSetupMotion = nil
            return reset(reason: "竖直冲击较大，请平稳起身")
        }
        // One brief sideways jolt need not erase the descent. Keep it in the
        // cycle's RMS check, and still reject sustained or severe movement.
        let briefJolt = tracking && dt <= 0.04 && sample.lateral < 0.8
            && (samples.last?.lateral ?? 1) < 0.15 && sample.rotation < 1.5
        guard sample.rotation < 3.5, sample.lateral < 0.55 || briefJolt else {
            lastSetupMotion = nil
            return reset(reason: "双手靠胸，减少晃动")
        }

        let vertical = sample.vertical - verticalBias
        filtered += dt / (0.035 + dt) * (vertical - filtered)
        let quiet = abs(filtered) < 0.022 && sample.lateral < 0.07 && sample.rotation < 0.55
        if quiet {
            still += dt
        } else if abs(filtered) < 0.03 && sample.lateral < 0.1 && sample.rotation < 0.85 {
            // A brief wrist tremor costs some settle time, not the entire quiet period.
            still = max(0, still - dt)
        } else {
            still = 0
        }
        samples.append(sample)
        if phase == .waiting {
            samples.removeAll { sample.timestamp - $0.timestamp > 0.35 }
            // Only an uninterrupted, quiet start can bypass the initial settling delay.
            // The complete movement must still pass evaluate() before it can count.
            if filtered > 0.05 || sample.rotation > 0.85 || sample.lateral > 0.10 {
                // A tap at startup can be almost vertical, with very little rotation.
                // Require a fresh descent pulse after it, just as after a wrist turn.
                if quickStartRemaining > 0 || sample.rotation > 0.85 {
                    lastSetupMotion = sample.timestamp
                }
                quickStartRemaining = 0
                if filtered > 0.05 {
                    // A tap or an upward flick must not bias the next descent's velocity.
                    return reset()
                }
            }
            // After clearing the impulse, require fresh quiet frames before rearming.
            if settledOnce && still >= 0.06 && samples.count >= 3 { ready = true }
            if still >= 0.35 {
                settledOnce = true
                ready = true
                // A small constant offset shifts the estimated reversal on every rep.
                // Measure it only at rest; freeze it throughout a continuous set.
                let mean = samples.reduce(0) { $0 + $1.vertical } / Double(samples.count)
                if abs(mean) < 0.018 { verticalBias = mean }
            }
            // The wrist can still be turning during the first part of the descent.
            // Confirm the motion first, then integrate from the start of the pulse.
            let afterSetup = lastSetupMotion.map { sample.timestamp - $0 < 0.5 } ?? false
            let recover = afterSetup && !ready
            guard filtered < -0.035 && (ready || quickStartRemaining > 0 || recover) else {
                quickStartRemaining = max(0, quickStartRemaining - dt)
                return nil
            }
            if recover {
                recoverDescent(dt: dt)
            } else {
                samples.removeAll { sample.timestamp - $0.timestamp > 0.14 }
                startDescent(at: sample.timestamp, dt: dt)
            }
            return nil
        }

        let previousSpeed = speed
        speed += vertical * dt * 9.80665
        let elapsed = sample.timestamp - onset
        if elapsed > 5.5 || samples.count > 600 {
            return reset(reason: "站稳后再做完整一次")
        }
        switch phase {
        case .descending where still >= 0.28 && elapsed - still < 0.45:
            // A tap or the tail of an interrupted rep can look like a descent.
            // Only discard a short impulse: a slow real descent also has a
            // low-acceleration interval while the wrist is still travelling.
            settledOnce = true
            return reset(ready: true)
        case .descending where filtered > 0.035 && elapsed > 0.12:
            // A short, shallow turn may reverse before the real descent begins.
            // Don't merge that setup motion into the first squat.
            if tentativeStart, abs(speed) < 0.25, samples.contains(where: { $0.rotation > 0.85 }) {
                lastSetupMotion = sample.timestamp
                return reset()
            }
            phase = .rising
        case .rising where filtered < -0.032 && elapsed > 0.52:
            // A fast wrist sweep can mimic a reversal before the squat. If the
            // wrist is still travelling down, this isn't braking at the top.
            // Wait for a distinct descent and discard only the turning lead-in.
            if speed < -0.20, elapsed < 1.3, samples.contains(where: { $0.rotation > 2.5 }) {
                recoverDescent(dt: dt)
            } else {
                phase = .braking
            }
        case .braking where still >= 0.14:
            let result = evaluate(duration: elapsed - still)
            // A completed, stationary return also establishes a baseline for quick starts.
            if case .rep = result { settledOnce = true }
            _ = reset(ready: true)
            return result
        case .braking:
            // With no pause, braking and the next descent share one negative pulse.
            // Wait for a definite reversal, then evaluate only up to the zero-speed boundary.
            if previousSpeed > 0 && speed <= 0 {
                topIndex = samples.count - (previousSpeed < -speed ? 1 : 0)
            }
            if speed < -0.12, filtered < -0.035, let topIndex, topIndex < samples.count,
               speed < -0.24 || sample.timestamp - samples[topIndex].timestamp >= 0.16 {
                let split = returnBoundary(near: topIndex)
                let next = Array(samples[split...])
                samples.removeSubrange(split...)
                let result = evaluate(duration: next[0].timestamp - onset)
                samples = next
                onset = next[0].timestamp
                speed = initialSpeed(next, fallback: dt)
                self.topIndex = nil
                phase = .descending
                return result
            }
        default:
            if still > 1.2 { return reset(reason: "起身站稳，完成一次") }
        }
        return nil
    }

    private mutating func startDescent(at timestamp: Double, dt: Double) {
        lastSetupMotion = nil
        quickStartRemaining = 0
        phase = .descending
        onset = timestamp
        speed = initialSpeed(samples, fallback: dt)
    }

    private mutating func recoverDescent(dt: Double) {
        let start = (samples.lastIndex { $0.vertical - verticalBias >= -0.015 } ?? -1) + 1
        let pulse = samples[start...]
        guard pulse.count >= 3, pulse.suffix(3).allSatisfy({ $0.vertical - verticalBias < -0.035 }) else { return }
        let settled = pulse.suffix(3).allSatisfy { $0.rotation < 1.25 && $0.lateral < 0.15 }
        // If wrist motion overlaps the squat, require sustained downward speed
        // before tracking. The full cycle still has to pass evaluate().
        if !settled {
            guard let first = pulse.first, let last = pulse.last, last.timestamp - first.timestamp >= 0.08,
                  last.rotation < 2.5, initialSpeed(pulse, fallback: dt) < -0.20 else { return }
        }
        samples.removeFirst(start)
        startDescent(at: samples[0].timestamp, dt: dt)
    }

    // A small bias moves the velocity crossing. Among nearby boundaries with
    // plausible drift, prefer the one returning to the initial wrist height.
    private func returnBoundary(near crossing: Int) -> Int {
        let center = samples[crossing].timestamp
        var best = crossing
        var bestError = Double.infinity
        var time = 0.0, velocity = 0.0, distance = 0.0
        for i in 0..<(samples.count - 1) {
            let dt = samples[i + 1].timestamp - samples[i].timestamp
            let dv = (samples[i].vertical - verticalBias) * 9.80665 * dt
            distance += (velocity + dv * 0.5) * dt
            velocity += dv
            time += dt
            let shift = abs(samples[i + 1].timestamp - center)
            guard shift <= 0.16, abs(velocity) <= min(0.22, time * 0.12) else { continue }
            let error = abs(distance - velocity * time * 0.5)
            if error < bestError {
                bestError = error
                best = i + 1
            }
        }
        return best
    }

    private func initialSpeed(_ frames: some Collection<MotionSample>, fallback: Double) -> Double {
        var previous = (frames.first?.timestamp ?? 0) - fallback
        var impulse = 0.0
        for frame in frames {
            impulse += (frame.vertical - verticalBias) * (frame.timestamp - previous)
            previous = frame.timestamp
        }
        return impulse * 9.80665
    }

    private mutating func reset(ready: Bool = false, reason: String? = nil) -> MotionEvent? {
        let interrupted = phase != .waiting
        quickStartRemaining = 0
        self.ready = ready
        phase = .waiting
        speed = 0
        topIndex = nil
        filtered = 0
        still = 0
        samples.removeAll(keepingCapacity: true)
        if interrupted, let reason { return .rejected(reason) }
        return nil
    }

    private mutating func evaluate(duration: Double) -> MotionEvent {
        guard (0.85...5.3).contains(duration), samples.count >= 2,
              let first = samples.first, let last = samples.last else {
            return .rejected("放慢一点，起身后稍停")
        }
        // Each sample represents one interval. Do not halve the first and last
        // impulses at a split between two reps, where neither endpoint is quiet.
        let firstStep = samples[1].timestamp - first.timestamp
        var previous = first.timestamp - firstStep
        var impulse = 0.0, lateral = 0.0, rotation = 0.0
        for frame in samples {
            let dt = frame.timestamp - previous
            previous = frame.timestamp
            impulse += frame.vertical * dt
            lateral += frame.lateral * frame.lateral * dt
            rotation += frame.rotation * frame.rotation * dt
        }
        let span = last.timestamp - first.timestamp + firstStep
        let drift = impulse / span
        let sway = sqrt(lateral / span)
        let twist = sqrt(rotation / span)
        guard sway < 0.15, twist < 1.25 else {
            return .rejected("双手靠胸，减少晃动")
        }
        guard abs(drift) < 0.035 else { return .rejected("起止动作不清，起身后稍停") }

        // Both endpoints should be stationary. Remove constant bias only within this cycle;
        // a nonzero final displacement still detects an incomplete return to standing.
        var velocity = 0.0, height = 0.0, depth = 0.0, travel = 0.0
        previous = first.timestamp - firstStep
        for frame in samples {
            let dt = frame.timestamp - previous
            previous = frame.timestamp
            let acceleration = (frame.vertical - drift) * 9.80665
            let step = (velocity + acceleration * dt * 0.5) * dt
            height += step
            travel += abs(step)
            depth = max(depth, -height)
            velocity += acceleration * dt
        }
        guard depth >= 0.17 else { return .rejected("手腕上下移动幅度较小") }
        guard depth <= 0.9 else { return .rejected("估算位移过大，请保持手位") }
        guard abs(height) < depth * 0.4 else { return .rejected("未检测到手腕回到起始高度") }
        guard travel < 2.45 * depth + height else { return .rejected("动作分界不清，起身后稍停") }

        let candidate = MotionProfile(depth: depth, duration: duration)
        let reference = profile ?? examples.first
        let depthRatio = depth / (reference?.depth ?? depth)
        let timeRatio = duration / (reference?.duration ?? duration)
        var confidenceLimit = 1.0
        if let reference, !reference.matches(candidate) {
            if profile != nil {
                // Wrist excursion at calibration can exceed trunk travel. Only relax
                // the relative depth floor for stable cycles that fully return.
                guard depthRatio < 0.60, depth >= 0.30, (0.65...1.55).contains(timeRatio),
                      abs(height) < depth * 0.22, sway < 0.10, twist < 0.85, abs(drift) < 0.02 else {
                    return .rejected("动作与校准差异大，可重新校准")
                }
                confidenceLimit = 0.7
            } else if examples.count == 1, let alternate, alternate.matches(candidate) {
                // Two consistent examples can outvote a single atypical first squat.
                examples = [alternate]
            } else {
                alternate = candidate
                return .rejected("幅度或节奏有差异，重做这次")
            }
        }

        if profile == nil {
            alternate = nil
            examples.append(candidate)
            if examples.count == 3 {
                let baseline = MotionProfile(depth: examples.map(\.depth).sorted()[1],
                                             duration: examples.map(\.duration).sorted()[1])
                profile = baseline
                return .calibrated(baseline)
            }
        }
        // Heuristic similarity, not an estimated probability of correctness.
        let mismatch = 0.32 * abs(log(depthRatio)) + 0.20 * abs(log(timeRatio))
        let noise = 0.35 * abs(height) / depth + 0.85 * sway + 0.08 * twist
        return .rep(confidence: max(0, min(confidenceLimit, 1 - mismatch - noise)))
    }
}
