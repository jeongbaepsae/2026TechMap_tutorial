import XCTest
import RealityKit
import TabletopKit
import Spatial
import simd
@testable import YachtDice

@MainActor
final class HandGraspTests: XCTestCase {
    private func finger(curled: Bool) -> HandGrasp.Finger {
        .init(knuckle: [0, 0, 0], middle: [0, 0.03, 0],
              distal: curled ? [0, 0.03, 0.02] : [0, 0.05, 0],
              tip: curled ? [0, 0.01, 0.025] : [0, 0.07, 0])
    }

    func testPowerGraspAcceptsThreeCurledFingers() {
        let grasp = HandGrasp(fingers: [finger(curled: false)] + Array(repeating: finger(curled: true), count: 3), thumbTip: [0.02, 0, 0])
        XCTAssertTrue(grasp.isClosed)
        XCTAssertFalse(grasp.isOpen)
    }

    func testPinchAndOpenHandDoNotGrabCup() {
        let pinch = HandGrasp(fingers: [finger(curled: true)] + Array(repeating: finger(curled: false), count: 3), thumbTip: [0, 0.01, 0.025])
        XCTAssertFalse(pinch.isClosed)
        let open = HandGrasp(fingers: Array(repeating: finger(curled: false), count: 4), thumbTip: [0.04, 0, 0])
        XCTAssertTrue(open.isOpen)
        XCTAssertFalse(open.isClosed)
    }

    func testKnuckleBendWithStraightSegmentsIsRecognized() {
        let bent = HandGrasp.Finger(knuckle: [0, 0, 0], middle: [0, 0, 0.03],
            distal: [0, 0, 0.05], tip: [0, 0, 0.07])
        let grasp = HandGrasp(fingers: [finger(curled: false), bent, bent, finger(curled: false)], thumbTip: .zero)
        XCTAssertTrue(grasp.isClosed)
    }

    func testModerateKnuckleBendAroundCupIsEnough() {
        let direction = SIMD3<Float>(0, cos(.pi * 50 / 180), sin(.pi * 50 / 180))
        let bent = HandGrasp.Finger(knuckle: .zero, middle: direction * 0.03, distal: direction * 0.05, tip: direction * 0.07)
        XCTAssertTrue(HandGrasp(fingers: [finger(curled: false), bent, bent, finger(curled: false)], thumbTip: .zero).isClosed)
    }

    func testOccludedLittleAndIndexFingersDoNotBlockMiddleRingGrasp() {
        var missing = finger(curled: false)
        missing.isTracked = false
        XCTAssertTrue(HandGrasp(fingers: [missing, finger(curled: true), finger(curled: true), missing], thumbTip: .zero).isClosed)
        XCTAssertFalse(HandGrasp(fingers: [finger(curled: true), missing, missing, missing], thumbTip: .zero).isClosed)
    }

    func testWorldToVolumeConversionIncludesTranslationAndRotation() {
        let worldFromGame = Transform(scale: [1, 1, 1], rotation: simd_quatf(angle: .pi / 3, axis: [0, 1, 0]), translation: [1, 0.8, -2]).matrix
        let gameFromHand = Transform(translation: [-0.18, 0.05, 0.015]).matrix
        let converted = HandCupCoordinates.gameFromHand(worldFromGame: worldFromGame, worldFromHand: worldFromGame * gameFromHand)
        XCTAssertEqual(converted.columns.3.x, -0.18, accuracy: 0.00001)
        XCTAssertEqual(converted.columns.3.y, 0.05, accuracy: 0.00001)
        XCTAssertEqual(converted.columns.3.z, 0.015, accuracy: 0.00001)
    }

    func testEstimatedOccludedJointsStillRecognizeGraspAndRelease() {
        var closed = finger(curled: true)
        closed.isTracked = false
        var open = finger(curled: false)
        open.isTracked = false
        let estimatedGrip = HandGrasp(fingers: [open, closed, closed, closed], thumbTip: .zero)
        XCTAssertTrue(estimatedGrip.isClosed)
        XCTAssertFalse(estimatedGrip.isOpen)
        XCTAssertTrue(HandGrasp(fingers: Array(repeating: open, count: 4), thumbTip: .zero).isOpen)
    }

    func testInvalidJointEstimatesDoNotGrab() {
        let invalid = HandGrasp.Finger(knuckle: .zero, middle: .zero, distal: .zero, tip: .zero, isTracked: false)
        XCTAssertFalse(HandGrasp(fingers: Array(repeating: invalid, count: 4), thumbTip: .zero).isClosed)
        let nan = HandGrasp.Finger(knuckle: [.nan, 0, 0], middle: .zero, distal: .zero, tip: .zero)
        XCTAssertFalse(nan.hasValidGeometry)
    }

    func testCupHasSystemInputTargetAndHitShape() {
        let cup = DiceCup()
        XCTAssertNotNil(cup.entity.components[InputTargetComponent.self])
        XCTAssertFalse(cup.entity.components[CollisionComponent.self]?.shapes.isEmpty ?? true)
    }

    func testPinchAndHandGraspShareOneRollOwner() {
        let game = makeReadyGame()
        XCTAssertTrue(game.beginSystemCupRoll(for: .init(44)))
        settleGame(game)
        XCTAssertEqual(game.cupInputSource, .system)
        XCTAssertFalse(game.startHandCup(sample: .init(pose: .identity, time: 0, isGripping: true)))
        XCTAssertFalse(game.beginSystemCupRoll(for: .init(45)))
        game.interruptCupInput()
        XCTAssertTrue(game.ownsRoll(.init(44)))
        game.cancelRoll(for: .init(45))
        settleGame(game)
        XCTAssertTrue(game.ownsRoll(.init(44)))
        game.cancelRoll(for: .init(44))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 0)
        XCTAssertTrue(game.canStartRoll)
        XCTAssertTrue(game.beginCupRoll(for: .init(46)))
        settleGame(game)
        XCTAssertFalse(game.beginSystemCupRoll(for: .init(47)))
    }

    func testGraspRequiresProximityInCupCoordinates() {
        XCTAssertTrue(HandGrasp.isNearCup(palmInCup: [0.06, 0.05, 0]))
        XCTAssertFalse(HandGrasp.isNearCup(palmInCup: [0.20, 0.05, 0]))
        XCTAssertFalse(HandGrasp.isNearCup(palmInCup: [0, 0.30, 0]))
    }

    func testInteriorCentersLeaveClearanceForRotatedTwoCentimeterDice() {
        for point in DiceCup.interiorCenters {
            let halfDiagonal: Float = sqrt(3) * 0.01
            XCTAssertLessThan(simd_length(SIMD2(point.x, point.z)) + halfDiagonal + 0.003, 0.037)
            XCTAssertGreaterThan(point.y - halfDiagonal, 0.004)
            XCTAssertLessThan(point.y + halfDiagonal + 0.003, DiceCup.height)
        }
    }

    func testNewModelsHaveExpectedMeterScale() {
        let cup = DiceCup().entity.visualBounds(relativeTo: nil)
        XCTAssertEqual(cup.extents.y, DiceCup.height, accuracy: 0.001)
        XCTAssertEqual(cup.extents.x, 0.0816, accuracy: 0.001)
        let die = cubeDie(index: 1).entity.visualBounds(relativeTo: nil)
        XCTAssertEqual(die.extents.x, 0.02, accuracy: 0.001)
        XCTAssertEqual(die.extents.y, 0.02, accuracy: 0.001)
        let tray = RoundTabletop().entity.visualBounds(relativeTo: nil)
        XCTAssertEqual(tray.extents.x, 0.225, accuracy: 0.001)
    }

    func testNewDieFaceMapping() {
        XCTAssertEqual(cubeFaceMap.value(for: TossableRepresentation.CubeFace.b), 5)
        XCTAssertEqual(cubeFaceMap.value(for: TossableRepresentation.CubeFace.e), 2)
    }

    func testLeavingSceneRestoresLoadedDiceBeforeClearingOwnership() {
        let game = makeReadyGame()
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        XCTAssertTrue(game.beginCupRoll(for: .init(44)))
        settleGame(game)
        game.tabletopGame.withCurrentSnapshot { snapshot in
            game.rememberLoadedDice(Dictionary(uniqueKeysWithValues: game.dice.map { ($0.id, snapshot.state(for: $0)) }), for: .init(44))
        }
        for die in game.dice { game.tabletopGame.addAction(.moveEquipment(matching: die.id, childOf: .cupID)) }
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.cancelForSceneChange()
        settleGame(game)
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.tabletopGame.withCurrentSnapshot { snapshot in
            for die in game.dice { XCTAssertEqual(snapshot.state(for: die).parentID, .tableID) }
        }
        game.finishRoll(for: .init(44))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 0)
        XCTAssertTrue(game.canStartRoll)
    }

    func testInterruptedHandInputDoesNotBecomeValidRest() {
        let game = makeReadyGame()
        game.cupInputSource = .hand
        game.handCupSample = .init(pose: .identity, time: 42, isGripping: true)
        XCTAssertTrue(game.beginCupRoll(for: .init(123)))
        settleGame(game)
        game.interruptCupInput()
        XCTAssertEqual(game.handCupSample?.isGripping, false)
        game.startNewGame()
        settleGame(game)
        XCTAssertNil(game.handCupSample)
        XCTAssertNil(game.cupInputSource)
        XCTAssertTrue(game.canStartRoll)
    }
}
