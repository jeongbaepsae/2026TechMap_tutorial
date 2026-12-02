import XCTest
import TabletopKit
import Spatial
import simd
@testable import YachtDice

@MainActor
final class CupInteractionTests: XCTestCase {
    func testJitterDoesNotPrepareCup() {
        var tracker = CupMotionTracker()
        for frame in 0..<300 {
            let t = Double(frame) / 60
            let result = tracker.sample(position: [Float(sin(t * 30)) * 0.003, 0.18, 0], time: t)
            XCTAssertFalse(result.shouldPour)
        }
        XCTAssertEqual(tracker.shakeCount, 0)
    }

    func testLiftingAndTiltingWithoutShakingDoesNotPour() {
        var tracker = CupMotionTracker()
        for frame in 0..<120 {
            let t = Double(frame) / 60
            let result = tracker.sample(position: [0, Float(t) * 0.1, 0], time: t)
            XCTAssertFalse(result.shouldPour)
        }
        XCTAssertFalse(tracker.isReady)
    }

    func testDemoMotionPoursOnceAtDifferentFrameRates() {
        for fps in [30, 60, 90] {
            var tracker = CupMotionTracker()
            var pourEvents = 0
            for frame in 0..<(fps * 5) {
                let t = Double(frame) / Double(fps)
                let pose = CupInteraction.demoPose(elapsed: t)
                let position = SIMD3<Float>(Float(pose.position.x), Float(pose.position.y), Float(pose.position.z))
                let result = tracker.sample(position: position, time: t)
                if result.shouldPour { pourEvents += 1 }
            }
            XCTAssertTrue(tracker.isReady, "fps=\(fps)")
            XCTAssertEqual(pourEvents, 1, "fps=\(fps)")
        }
    }

    func testUprightRestPoursWithoutMovingOverBoard() {
        var tracker = preparedTracker()
        var events = 0
        for frame in 0..<60 {
            // Rest at the cup dock, outside the felt. The automatic pour takes it to the felt.
            let t = 2 + Double(frame) / 60
            if tracker.sample(position: [0, 0.18, 0.29], time: t).shouldPour { events += 1 }
        }
        XCTAssertEqual(events, 1)
    }

    func testContinuingShakesNeverPour() {
        var tracker = CupMotionTracker()
        for frame in 0..<600 {
            let t = Double(frame) / 60
            XCTAssertFalse(tracker.sample(position: [Float(sin(t * 14)) * 0.075, 0.18, 0], time: t).shouldPour)
        }
        XCTAssertTrue(tracker.isReady)
    }

    func testReadyCupPoursWithNaturalHandDrift() {
        var tracker = preparedTracker()
        var pours = 0
        for frame in 0..<120 {
            let t = Double(frame) / 60
            let drift = Float(sin(t * 18)) * 0.014
            if tracker.sample(position: [drift, 0.18, 0], time: 2 + t).shouldPour { pours += 1 }
        }
        XCTAssertEqual(pours, 1)
    }

    func testReleaseAfterThreeShakesPoursExactlyOnce() {
        var tracker = preparedTracker()
        XCTAssertTrue(tracker.release())
        XCTAssertFalse(tracker.release())
        XCTAssertFalse(tracker.sample(position: [0, 0.18, 0], time: 2).shouldPour)
    }

    func testReleaseWithoutShakingDoesNotRoll() {
        var tracker = CupMotionTracker()
        XCTAssertFalse(tracker.release())
        XCTAssertFalse(tracker.didPour)
    }

    func testIntentionalReleaseAndTrackingInterruptionAreDifferent() {
        let game = makeReadyGame()
        game.cupInputSource = .hand
        game.handCupSample = .init(pose: .identity, time: 42, isGripping: true)
        game.releaseHandCup()
        XCTAssertEqual(game.handCupSample?.endReason, .released)
        game.handCupSample = .init(pose: .identity, time: 42, isGripping: true)
        game.interruptCupInput()
        XCTAssertEqual(game.handCupSample?.endReason, .interrupted)
    }

    func testAutomaticHandoffKeepsLockAndRestartInvalidatesContinuation() async {
        let game = makeReadyGame()
        XCTAssertTrue(game.beginSystemCupRoll(for: .init(80)))
        settleGame(game)
        game.updateCupProgress(for: .init(80), shakes: 3, overBoard: true)
        XCTAssertTrue(game.continueCupPour(after: .init(80), from: .identity))
        XCTAssertTrue(game.isRolling)
        XCTAssertFalse(game.ownsRoll(.init(80)))
        XCTAssertFalse(game.canStartRoll)
        XCTAssertFalse(game.canCommitScore)
        XCTAssertFalse(game.beginSystemCupRoll(for: .init(81)))
        game.finishRoll(for: .init(80))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 0)
        game.startNewGame()
        settleGame(game)
        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(game.canStartRoll)
        XCTAssertNil(game.consumeAutomaticPourPose())
        XCTAssertEqual(game.rollCount, 0)
    }

    func testAutomaticHandoffConsumesPoseOnceAndCommitsOneRoll() {
        let game = makeReadyGame()
        XCTAssertTrue(game.beginSystemCupRoll(for: .init(80)))
        settleGame(game)
        game.updateCupProgress(for: .init(80), shakes: 3, overBoard: true)
        XCTAssertTrue(game.continueCupPour(after: .init(80), from: .identity))
        XCTAssertTrue(game.beginCupRoll(for: .init(81)))
        settleGame(game)
        XCTAssertNotNil(game.consumeAutomaticPourPose())
        XCTAssertNil(game.consumeAutomaticPourPose())
        game.finishRoll(for: .init(81))
        settleGame(game)
        game.finishRoll(for: .init(81))
        settleGame(game)
        game.finishRoll(for: .init(80))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 1)
        XCTAssertTrue(game.canCommitScore)
    }

    func testTrackingGapDoesNotTurnIntoAPour() {
        var tracker = preparedTracker()
        _ = tracker.sample(position: [0, 0.18, 0], time: 2)
        XCTAssertFalse(tracker.sample(position: [0, 0.18, 0], time: 5).shouldPour)
        XCTAssertFalse(tracker.sample(position: [0, 0.18, 0], time: 5.1).shouldPour)
    }

    func testCupUsesSharedRollLockAndPreservesHeldDice() {
        let game = makeReadyGame()
        XCTAssertTrue(game.beginRoll(for: .init(1), controlling: game.dice[0]))
        settleGame(game)
        game.finishRoll(for: .init(1))
        settleGame(game)
        game.toggleHold(at: 0)
        settleGame(game)
        XCTAssertTrue(game.beginCupRoll(for: .init(2)))
        settleGame(game)
        XCTAssertEqual(game.rollableDice.count, 4)
        XCTAssertFalse(game.rollableDice.contains(where: { $0.id == game.dice[0].id }))
        XCTAssertFalse(game.beginRoll(for: .init(3), controlling: game.dice[1]))
        game.cancelRoll(for: .init(3))
        settleGame(game)
        XCTAssertTrue(game.ownsRoll(.init(2)))
        XCTAssertFalse(game.canCommitScore)
        game.finishRoll(for: .init(2))
        settleGame(game)
        game.finishRoll(for: .init(2))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 2)
        XCTAssertTrue(game.isHeld(game.dice[0]))
    }

    func testCancellingLoadedCupDoesNotConsumeRoll() {
        let game = makeReadyGame()
        XCTAssertTrue(game.beginCupRoll(for: .init(1)))
        settleGame(game)
        game.updateCupProgress(for: .init(1), shakes: 3, overBoard: true)
        game.cancelRoll(for: .init(1))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 0)
        XCTAssertEqual(game.cupPhase, .idle)
        XCTAssertEqual(game.cupShakeCount, 0)
        XCTAssertTrue(game.canStartRoll)
    }

    func testRestartClearsCupAndRejectsOldOutcomes() {
        let game = makeReadyGame()
        XCTAssertTrue(game.beginCupRoll(for: .init(1)))
        settleGame(game)
        game.updateCupProgress(for: .init(1), shakes: 3, overBoard: true)
        game.markCupPouring(for: .init(1))
        game.startNewGame()
        settleGame(game)
        game.finishRoll(for: .init(1))
        settleGame(game)
        game.updateCupProgress(for: .init(1), shakes: 3, overBoard: true)
        XCTAssertEqual(game.rollCount, 0)
        XCTAssertEqual(game.cupPhase, .idle)
        XCTAssertEqual(game.cupShakeCount, 0)
        XCTAssertTrue(game.canStartRoll)
    }

    func testCupRejectsAllHeldAndFourthRoll() {
        let game = makeReadyGame()
        XCTAssertTrue(game.beginRoll(for: .init(1), controlling: game.dice[0]))
        settleGame(game)
        game.finishRoll(for: .init(1))
        settleGame(game)
        for index in 0..<5 { game.toggleHold(at: index) }
        settleGame(game)
        XCTAssertFalse(game.beginCupRoll(for: .init(2)))
        for index in 0..<5 { game.toggleHold(at: index) }
        settleGame(game)
        for id in 2...3 {
            XCTAssertTrue(game.beginCupRoll(for: .init(id)))
            settleGame(game)
            game.finishRoll(for: .init(id))
            settleGame(game)
        }
        XCTAssertFalse(game.beginCupRoll(for: .init(4)))
        XCTAssertEqual(game.rollCount, 3)
    }

    func testPourBoundsExcludeRimAndLowPositions() {
        XCTAssertTrue(RoundTabletop.allowsPour(at: [0, 0.18, 0]))
        XCTAssertFalse(RoundTabletop.allowsPour(at: [0.4, 0.18, 0]))
        XCTAssertFalse(RoundTabletop.allowsPour(at: [0, 0.03, 0]))
        XCTAssertFalse(RoundTabletop.allowsPour(at: [0, 0.18, 0.3]))
    }

    private func preparedTracker() -> CupMotionTracker {
        var tracker = CupMotionTracker()
        for frame in 0..<120 {
            let t = Double(frame) / 60
            _ = tracker.sample(position: [Float(sin(t * 14)) * 0.075, 0.18, 0], time: t)
        }
        XCTAssertTrue(tracker.isReady)
        return tracker
    }
}
