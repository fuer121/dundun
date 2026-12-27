import XCTest
@testable import SquatCore

final class MotionDetectorTests: XCTestCase {
    private struct Replay {
        var detector = MotionDetector()
        var time = 0.0
        var counts: [Double] = []
        var profile: MotionProfile?
        var rejected = 0
        var sawDescent = false

        mutating func feed(vertical: Double, lateral: Double = 0, rotation: Double = 0) {
            let frame = MotionSample(timestamp: time, vertical: vertical, lateral: lateral, rotation: rotation)
            time += 0.02
            let event = detector.ingest(frame)
            if detector.isDown { sawDescent = true }
            switch event {
            case .rep(let score): counts.append(score)
            case .calibrated(let baseline): profile = baseline
            case .rejected: rejected += 1
            case .none: break
            }
        }

        mutating func stand(_ seconds: Double = 0.5) {
            for _ in 0..<Int(seconds * 50) { feed(vertical: 0) }
        }

        // The button tap and wrist turn can precede the squat with no pause.
        mutating func bringWatchToChest() {
            stand()
            for _ in 0..<10 { feed(vertical: -0.08, lateral: 0.07, rotation: 1.8) }
            for _ in 0..<5 { feed(vertical: 0.02, lateral: 0.09, rotation: 3.7) }
            for _ in 0..<6 { feed(vertical: 0.12, lateral: 0.08, rotation: 2.1) }
            feed(vertical: 0.04, lateral: 0.12, rotation: 0.8)
        }

        // A fast sweep of the watch ends in a weak upward pulse. The watch
        // is still moving down when the actual squat starts.
        mutating func sweepBeforeDescent() {
            stand()
            for _ in 0..<12 { feed(vertical: -0.22) }
            for _ in 0..<10 { feed(vertical: -0.14, lateral: 0.09, rotation: 2.9) }
            for _ in 0..<10 { feed(vertical: 0.07, rotation: 1.5) }
        }

        // Differentiate a smooth half-cosine displacement twice to obtain acceleration in g.
        mutating func move(_ meters: Double, in seconds: Double, lateral: Double = 0,
                           rotation: Double = 0, noise: Double = 0) {
            let steps = Int(seconds * 50)
            let peak = meters * pow(.pi / seconds, 2) / (2 * 9.80665)
            for i in 0..<steps {
                let t = (Double(i) + 0.5) / Double(steps)
                let v = peak * cos(.pi * t) + noise * sin(81 * time)
                feed(vertical: v, lateral: lateral, rotation: rotation)
            }
        }

        mutating func squat(_ depth: Double = 0.36, in seconds: Double = 2, pause: Double = 0.3) {
            move(-depth, in: seconds / 2)
            move(depth, in: seconds / 2)
            stand(pause)
        }

        // Three smooth acceleration pulses, with a sharper reversal at the bottom.
        mutating func briskSquat(peak: Double, disturbedFrames: Int = 0, pause: Double = 0.3) {
            for i in 0..<76 {
                func pulse(_ center: Double) -> Double {
                    let x = abs(Double(i) + 0.5 - center) / 10
                    return x < 1 ? (1 + cos(.pi * x)) / 2 : 0
                }
                let a = peak * (pulse(38) - 0.5 * (pulse(14) + pulse(62)))
                feed(vertical: a, lateral: (20..<(20 + disturbedFrames)).contains(i) ? 0.59 : 0.04, rotation: 0.3)
            }
            stand(pause)
        }
    }

    private let baseline = MotionProfile(depth: 0.36, duration: 2)

    func testFastSetupSweepDoesNotConsumeTheFirstTwoReps() {
        for pause in [0.0, 0.5] {
            var replay = Replay(detector: MotionDetector(profile: baseline))
            replay.sweepBeforeDescent()
            XCTAssertTrue(replay.counts.isEmpty)
            replay.squat(pause: pause)
            if pause > 0 { XCTAssertEqual(replay.counts.count, 1) }
            replay.squat()
            XCTAssertEqual(replay.counts.count, 2)
            XCTAssertEqual(replay.rejected, 0)
        }
    }

    func testFastSetupSweepStillRequiresACompleteSquat() {
        for (depth, rise) in [(0.0, 0.0), (0.12, 0.12), (0.36, 0.14)] {
            var replay = Replay(detector: MotionDetector(profile: baseline))
            replay.sweepBeforeDescent()
            replay.move(-depth, in: 1)
            replay.move(rise, in: 1)
            replay.stand()
            XCTAssertTrue(replay.counts.isEmpty)
            replay.squat()
            XCTAssertEqual(replay.counts.count, 1)
        }
    }

    func testColdStartTapDoesNotBlockTheSetUntilALongPause() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.feed(vertical: 0.2)
        replay.stand(0.14)
        replay.squat(pause: 0.22)
        XCTAssertEqual(replay.counts.count, 1)
        replay.squat(pause: 0.5)
        XCTAssertEqual(replay.counts.count, 2)
        for _ in 0..<20 { replay.squat(pause: 0.22) }
        replay.stand()
        XCTAssertEqual(replay.counts.count, 22)
    }

    func testTapSettlesBeforeSlowDescentAndBottomPause() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        for _ in 0..<5 { replay.feed(vertical: -0.055) }
        replay.stand(0.55)
        XCTAssertTrue(replay.detector.canStart)
        replay.move(-0.36, in: 2)
        replay.stand(0.5)
        replay.move(0.36, in: 1.4)
        replay.stand()
        XCTAssertEqual(replay.counts.count, 1)
        XCTAssertEqual(replay.rejected, 0)
    }

    func testBriskReversalsAtStartAndMidSetDoNotDropReps() {
        let profile = MotionProfile(depth: 0.58, duration: 2)
        for pause in [0.0, 0.3] {
            var replay = Replay(detector: MotionDetector(profile: profile))
            replay.stand()
            for i in 1...20 {
                let peak = [1, 2, 3, 7].contains(i) ? 1.25 : 1.0
                replay.briskSquat(peak: peak, pause: pause)
                if pause > 0 { XCTAssertEqual(replay.counts.count, i) }
            }
            replay.stand()
            XCTAssertEqual(replay.counts.count, 20)
            XCTAssertEqual(replay.rejected, 0)
        }
    }

    func testIsolatedLateralGlitchDoesNotEraseGoodVerticalMotion() {
        let profile = MotionProfile(depth: 0.5, duration: 2)
        for duration in [1, 5] {
            var replay = Replay(detector: MotionDetector(profile: profile))
            replay.stand()
            replay.briskSquat(peak: 1.0, disturbedFrames: duration)
            XCTAssertEqual(replay.counts.count, duration == 1 ? 1 : 0)
            replay.stand()
            replay.squat(0.5)
            XCTAssertEqual(replay.counts.count, duration == 1 ? 2 : 1)
        }
    }

    func testImpactOrIncompleteRiseStillDoesNotCount() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.stand()
        replay.move(-0.36, in: 1)
        replay.feed(vertical: 1.24)
        replay.move(0.36, in: 1)
        replay.stand()
        replay.move(-0.36, in: 1)
        replay.feed(vertical: 1.24)
        replay.stand()
        XCTAssertTrue(replay.counts.isEmpty)
    }

    func testSlowSetupTurnDoesNotMergeAnIncompleteSquatWithTheNextRep() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.stand()
        for _ in 0..<10 { replay.feed(vertical: -0.09, lateral: 0.07, rotation: 1.1) }
        for _ in 0..<6 { replay.feed(vertical: 0.01, lateral: 0.11, rotation: 1.8) }
        for _ in 0..<8 { replay.feed(vertical: 0.11, lateral: 0.08, rotation: 1.2) }
        replay.move(-0.36, in: 1)
        replay.move(0.15, in: 1)
        replay.stand()
        XCTAssertTrue(replay.counts.isEmpty)
        replay.squat()
        XCTAssertEqual(replay.counts.count, 1)
    }

    func testDescentStartsWhileWatchIsStillTurning() {
        // A full downward impulse begins before lateral movement settles. Losing
        // the first part biases the return height in both directions.
        for overlap in [8, 12, 15] {
            for rise in [0.50, 0.20] {
                var replay = Replay(detector: MotionDetector(profile: MotionProfile(depth: 0.50, duration: 2)))
                replay.bringWatchToChest()
                for i in 0..<50 {
                    let v = -0.50 * .pi * .pi / (2 * 9.80665) * cos(.pi * (Double(i) + 0.5) / 50)
                    replay.feed(vertical: v, lateral: i < overlap ? 0.18 : 0.04,
                                rotation: i < overlap ? 1.6 : 0.3)
                }
                replay.move(rise, in: 1)
                replay.stand()
                let expected = rise == 0.50 ? 1 : 0
                XCTAssertEqual(replay.counts.count, expected, "overlap: \(overlap), rise: \(rise)")
                replay.squat(0.5)
                XCTAssertEqual(replay.counts.count, expected + 1)
            }
        }
    }

    func testFirstSquatImmediatelyAfterWristTurnCountsBeforeTheSecondStarts() {
        for settle in [0.0, 0.12, 0.24] {
            var training = Replay(detector: MotionDetector(profile: baseline))
            training.bringWatchToChest()
            training.stand(settle)
            for expected in 1...5 {
                training.squat()
                XCTAssertEqual(training.counts.count, expected, "settle: \(settle)")
            }
            XCTAssertEqual(training.rejected, 0)
        }

        var calibration = Replay()
        calibration.bringWatchToChest()
        for expected in 1...3 {
            calibration.squat()
            XCTAssertEqual(calibration.detector.progress, expected)
        }
        XCTAssertNotNil(calibration.profile)
    }

    func testWristTurnRecoveryRequiresAnUninterruptedFullRep() {
        var turn = Replay(detector: MotionDetector(profile: baseline))
        turn.bringWatchToChest()
        turn.stand(1)
        XCTAssertTrue(turn.counts.isEmpty)
        var partial = Replay(detector: MotionDetector(profile: baseline))
        partial.bringWatchToChest()
        partial.move(-0.36, in: 1)
        partial.move(0.15, in: 1)
        partial.stand()
        XCTAssertTrue(partial.counts.isEmpty)
        var gap = Replay(detector: MotionDetector(profile: baseline))
        gap.bringWatchToChest()
        gap.time += 0.16
        gap.squat()
        XCTAssertTrue(gap.counts.isEmpty)
        gap.stand()
        gap.squat()
        XCTAssertEqual(gap.counts.count, 1)
    }

    func testThreeContinuousRepsAfterBiasChangesDuringMotion() {
        let profile = MotionProfile(depth: 0.686, duration: 1.99)
        for offset in [-0.009, 0.0, 0.009] {
            for smooth in [false, true] {
                var replay = Replay(detector: MotionDetector(profile: profile))
                replay.stand()
                for rep in 0..<3 {
                    // Both profiles move 48 cm each way in one second. The quintic
                    // trajectory also has zero acceleration at both turnarounds.
                    for i in 0..<100 {
                        let t = (Double(i % 50) + 0.5) / 50
                        let shape = smooth ? 60 * t * (1 - t) * (1 - 2 * t) : 0.5 * .pi * .pi * cos(.pi * t)
                        let vertical = (i < 50 ? -0.48 : 0.48) * shape / 9.80665
                        replay.feed(vertical: vertical + (rep == 0 ? 0 : offset), lateral: 0.024, rotation: 0.26)
                    }
                }
                for _ in 0..<30 { replay.feed(vertical: offset) }
                XCTAssertEqual(replay.counts.count, 3, "offset \(offset) smooth \(smooth)")
                XCTAssertEqual(replay.rejected, 0)
            }
        }
    }

    func testIncompleteRiseBetweenContinuousMovementsIsNotACompleteRep() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.stand()
        replay.move(-0.40, in: 1)
        replay.move(0.15, in: 1)
        replay.move(-0.15, in: 1)
        replay.move(0.40, in: 1)
        replay.stand()
        XCTAssertLessThanOrEqual(replay.counts.count, 1)
    }

    func testQuickStartCanRecoverFromPulseAfterFirstAcceptedRep() {
        for leadIn in [0.0, 0.1, 0.5] {
            var replay = Replay(detector: MotionDetector(profile: baseline))
            replay.stand(leadIn)
            replay.squat(pause: 0.26)
            XCTAssertEqual(replay.counts.count, 1)
            replay.feed(vertical: 0.24)
            replay.stand(0.10)
            replay.squat()
            replay.squat()
            XCTAssertEqual(replay.counts.count, 3, "lead-in: \(leadIn)")
        }
    }

    func testQuickStartDoesNotPromoteAnIncompleteReturnToReady() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.move(-0.36, in: 1)
        replay.move(0.15, in: 1)
        replay.stand(0.26)
        replay.feed(vertical: 0.24)
        replay.stand(0.10)
        XCTAssertFalse(replay.detector.canStart)
        XCTAssertTrue(replay.counts.isEmpty)
    }

    func testReadyPulseDoesNotLockOutAnEntireSet() {
        for spike in [0.24, 1.15] {
            var replay = Replay(detector: MotionDetector(profile: baseline))
            replay.stand()
            XCTAssertTrue(replay.detector.canStart)
            replay.feed(vertical: spike)
            replay.stand(0.22)
            XCTAssertTrue(replay.detector.canStart)
            for _ in 0..<10 { replay.squat(pause: 0.16) }
            replay.stand()
            XCTAssertEqual(replay.counts.count, 10)
        }
    }

    func testImmediateContinuousSetAfterBriefDisturbance() {
        for spike in [0.21, 1.15] {
            var replay = Replay(detector: MotionDetector(profile: baseline))
            replay.stand()
            replay.feed(vertical: spike)
            replay.stand(0.08)
            for _ in 0..<10 { replay.squat(pause: 0) }
            replay.stand()
            XCTAssertEqual(replay.counts.count, 10)
        }
    }

    func testLargeWristExcursionAtCalibrationDoesNotVetoCleanReturns() {
        let large = MotionProfile(depth: 0.686, duration: 1.99)
        var replay = Replay(detector: MotionDetector(profile: large))
        replay.stand()
        for _ in 0..<10 { replay.squat(0.36, in: 2) }
        XCTAssertEqual(replay.counts.count, 10)
        XCTAssertTrue(replay.counts.allSatisfy { $0 < 0.8 })
        replay.squat(0.22)
        replay.move(-0.36, in: 1)
        replay.move(0.18, in: 1)
        replay.stand()
        replay.move(-0.36, in: 1, rotation: 1.15)
        replay.move(0.36, in: 1, rotation: 1.15)
        replay.stand()
        XCTAssertEqual(replay.counts.count, 10)
    }

    func testRecoveryDoesNotCountWristImpulsesAlone() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.stand()
        for _ in 0..<10 {
            replay.feed(vertical: 0.35)
            replay.feed(vertical: -0.25)
            replay.stand(0.22)
        }
        XCTAssertTrue(replay.counts.isEmpty)
    }

    func testQuickStartCountsFirstOfTenWithoutDoubleCounting() {
        for leadIn in [0.0, 0.08, 0.20, 0.32] {
            var replay = Replay(detector: MotionDetector(profile: baseline))
            replay.stand(leadIn)
            for rep in 1...10 {
                replay.squat()
                XCTAssertEqual(replay.counts.count, rep, "lead-in \(leadIn), rep \(rep)")
                if replay.counts.count != rep { break }
            }
        }
    }

    func testQuickStartCalibrationNeedsOnlyThreeFullMovements() {
        var replay = Replay()
        replay.stand(0.12)
        replay.squat(0.34, in: 1.8)
        replay.squat(0.38)
        replay.squat(0.36, in: 2.2)
        XCTAssertNotNil(replay.profile)
        XCTAssertEqual(replay.detector.progress, 3)
    }

    func testQuickStartRejectsArmMovementHalfRepAndInterruptedSamples() {
        var turn = Replay(detector: MotionDetector(profile: baseline))
        turn.move(-0.36, in: 1, lateral: 0.18, rotation: 1.6)
        turn.move(0.36, in: 1, lateral: 0.18, rotation: 1.6)
        turn.stand()
        XCTAssertTrue(turn.counts.isEmpty)
        var partial = Replay(detector: MotionDetector(profile: baseline))
        partial.move(-0.36, in: 1)
        partial.move(0.15, in: 1)
        partial.stand()
        XCTAssertTrue(partial.counts.isEmpty)
        var gap = Replay(detector: MotionDetector(profile: baseline))
        gap.stand(0.08)
        gap.time += 0.5
        gap.squat()
        XCTAssertTrue(gap.counts.isEmpty)
        gap.stand()
        gap.squat()
        XCTAssertEqual(gap.counts.count, 1)
    }

    func testWatchFreeFallAndLateralMotion() {
        // Face up: the accelerometer reads -1 g at rest and zero during free fall.
        let falling = MotionSample.fromWatch(timestamp: 0, userAcceleration: SIMD3(0, 0, 1),
                                              gravity: SIMD3(0, 0, -1), rotationRate: .zero)
        XCTAssertEqual(falling.vertical, -1, accuracy: 0.001)
        let sideways = MotionSample.fromWatch(timestamp: 1, userAcceleration: SIMD3(0.2, 0, 0),
                                               gravity: SIMD3(0, 0, -1), rotationRate: .zero)
        XCTAssertEqual(sideways.vertical, 0, accuracy: 0.001)
        XCTAssertEqual(sideways.lateral, 0.2, accuracy: 0.001)
    }

    func testWatchCalibrationFromThreeAxisSamples() {
        let directions: [SIMD3<Double>] = [SIMD3(0, 0, -1), SIMD3(1, 0, 0), SIMD3(0, -0.8, 0.6)]
        for gravity in directions {
            var detector = MotionDetector()
            var sawDescent = false
            var calibrated = false
            for frame in 0..<420 {
                let i = frame % 140 - 25
                // The measured load drops below 1 g as the wearer begins to descend.
                let load = (0..<100).contains(i) ? 1 - 0.18 * cos((Double(i) + 0.5) * .pi / 50) : 1
                let sample = MotionSample.fromWatch(timestamp: Double(frame) / 50,
                    userAcceleration: gravity * load - gravity, gravity: gravity, rotationRate: .zero)
                if case .calibrated = detector.ingest(sample) { calibrated = true }
                if frame < 55 && detector.isDown { sawDescent = true }
            }
            XCTAssertTrue(sawDescent, "No descent for gravity \(gravity)")
            XCTAssertEqual(detector.progress, 3)
            XCTAssertTrue(calibrated)
        }
    }

    func testContinuousRepsWithoutTopPauseStaySeparate() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.stand()
        for seconds in [2.0, 2.0, 1.8, 2.2, 1.6, 2.4] {
            replay.squat(in: seconds, pause: 0)
        }
        replay.stand()
        XCTAssertEqual(replay.counts.count, 6)
        XCTAssertEqual(replay.rejected, 0)
    }

    func testThreeConsistentSquatsCalibrateAndProfileCanBeRestored() throws {
        var replay = Replay()
        replay.stand()
        replay.squat(0.36)
        replay.squat(0.34)
        XCTAssertEqual(replay.detector.progress, 2)
        XCTAssertNil(replay.profile)
        replay.squat(0.39)
        XCTAssertEqual(replay.counts.count, 2)
        let profile = try XCTUnwrap(replay.profile)
        XCTAssertEqual(profile.depth, 0.36, accuracy: 0.02)
        let restored = try JSONDecoder().decode(MotionProfile.self, from: JSONEncoder().encode(profile))
        var training = Replay(detector: MotionDetector(profile: restored))
        training.stand()
        for seconds in [1.4, 1.8, 2.0, 2.4, 3.2] {
            training.squat(in: seconds)
        }
        XCTAssertTrue(training.sawDescent)
        XCTAssertFalse(training.detector.isDown)
        XCTAssertEqual(training.counts.count, 5)
        XCTAssertTrue(training.counts.allSatisfy { (0...1).contains($0) })
        XCTAssertEqual(training.rejected, 0)
    }

    func testNoisyAsymmetricRepWithBottomPauseScoresBelowBaseline() throws {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.stand()
        replay.squat()
        replay.move(-0.34, in: 1.2, lateral: 0.04, rotation: 0.4, noise: 0.015)
        replay.stand(0.4)
        replay.move(0.34, in: 0.8, lateral: 0.04, rotation: 0.4, noise: 0.015)
        replay.stand()
        XCTAssertEqual(replay.counts.count, 2)
        XCTAssertGreaterThan(try XCTUnwrap(replay.counts.first), try XCTUnwrap(replay.counts.last))
    }

    func testInconsistentThirdCalibrationRepDoesNotEraseEarlierReps() {
        var replay = Replay()
        replay.stand()
        replay.squat()
        replay.squat()
        replay.squat(0.19)
        XCTAssertNil(replay.profile)
        XCTAssertEqual(replay.rejected, 1)
        XCTAssertEqual(replay.detector.progress, 2)
        replay.squat()
        XCTAssertNotNil(replay.profile)
    }

    func testUnrepresentativeFirstRepDoesNotTrapCalibration() throws {
        var replay = Replay()
        replay.stand()
        replay.squat(0.19)
        for depth in [0.36, 0.38, 0.34] { replay.squat(depth) }
        XCTAssertEqual(try XCTUnwrap(replay.profile).depth, 0.36, accuracy: 0.02)
    }

    func testBriefWristTremorAtRestDoesNotBlockCalibration() {
        var replay = Replay()
        for cycle in 0...3 {
            for i in 0..<30 { replay.feed(vertical: 0, rotation: i % 6 == 0 ? 0.62 : 0.14) }
            if cycle < 3 { replay.squat(pause: 0) }
        }
        XCTAssertNotNil(replay.profile)
    }

    func testSustainedWristMotionIsNotReadyForCalibration() {
        var replay = Replay()
        for _ in 0..<100 { replay.feed(vertical: 0, rotation: 0.72) }
        XCTAssertFalse(replay.detector.canStart)
        replay.squat()
        XCTAssertEqual(replay.detector.progress, 0)
    }

    func testContinuousSquatsWithSensorBias() {
        for bias in [-0.007, 0.007] {
            var replay = Replay(detector: MotionDetector(profile: baseline))
            for _ in 0..<25 { replay.feed(vertical: bias) }
            for _ in 0..<8 {
                for i in 0..<100 {
                    let g = -0.18 * cos((Double(i) + 0.5) * .pi / 50)
                    replay.feed(vertical: g + bias + 0.004 * sin(73 * replay.time), lateral: 0.04, rotation: 0.25)
                }
            }
            for _ in 0..<30 { replay.feed(vertical: bias) }
            XCTAssertEqual(replay.counts.count, 8, "bias: \(bias)")
        }
    }

    func testWristShakeWalkingAndShortBouncesAreNotSquats() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.stand()
        for i in 0..<300 {
            replay.feed(vertical: 0.16 * sin(Double(i) * 0.23), lateral: 0.08, rotation: 1.3)
        }
        replay.stand(2)
        replay.move(-0.36, in: 1, rotation: 2.0)
        replay.move(0.36, in: 1, rotation: 2.0)
        replay.stand()
        replay.move(-0.36, in: 1, lateral: 0.27)
        replay.move(0.36, in: 1, lateral: 0.27)
        replay.stand()
        replay.squat(0.10, in: 1.4)
        replay.squat(0.20)
        XCTAssertTrue(replay.counts.isEmpty)
        XCTAssertGreaterThan(replay.rejected, 0)
    }

    func testPartialReturnAndSitDownDoNotCount() {
        var replay = Replay(detector: MotionDetector(profile: baseline))
        replay.stand()
        replay.move(-0.40, in: 1)
        replay.move(0.16, in: 1)
        replay.stand(2)
        replay.move(-0.36, in: 1)
        replay.stand(3)
        replay.move(0.36, in: 1)
        replay.stand(2)
        XCTAssertTrue(replay.counts.isEmpty)
        replay.squat()
        XCTAssertEqual(replay.counts.count, 1)
    }

    func testBrokenFramesDiscardInFlightMovementAndRecover() {
        for gap in [0.5, -1, 0] {
            var replay = Replay(detector: MotionDetector(profile: baseline))
            replay.stand()
            replay.move(-0.36, in: 1)
            if gap == 0 { replay.feed(vertical: .nan) } else { replay.time += gap }
            replay.move(0.36, in: 1)
            replay.stand()
            XCTAssertFalse(replay.detector.isDown)
            XCTAssertTrue(replay.counts.isEmpty)
            replay.squat()
            XCTAssertEqual(replay.counts.count, 1)
        }
    }
}
