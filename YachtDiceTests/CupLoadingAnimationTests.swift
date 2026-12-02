import XCTest
import RealityKit
import TabletopKit
import simd
@testable import YachtDice

@MainActor
final class CupLoadingAnimationTests: XCTestCase {
    func testDiceClearTheWallAndRimOnBothSidesOfEverySeat() {
        // A 2 cm die can present a corner, not just its half-width, to the rim.
        let cornerRadius: Float = sqrt(3) * 0.01
        let innerRadius: Float = 0.034
        for seat in 0..<4 {
            let angle = Float(seat) * .pi / 2
            for side: Float in [-1, 1] {
                let start = SIMD3<Float>(side * 0.18 * cos(angle) + 0.165 * sin(angle),
                    0.01, -side * 0.18 * sin(angle) + 0.165 * cos(angle))
                for destination in DiceCup.interiorCenters {
                    for frame in 0...240 {
                        let p = CupLoadingAnimation.position(from: start, to: destination, progress: Double(frame) / 240)
                        let radius = hypot(p.x, p.z)
                        if p.y - cornerRadius < DiceCup.height {
                            XCTAssertTrue(radius - cornerRadius > DiceCup.radius || radius + cornerRadius < innerRadius,
                                "Die intersects the cup wall at \(p)")
                        }
                    }
                }
            }
        }
    }

    func testPathEndsInsideCupAndIsContinuousAtEachWaypoint() {
        let start = SIMD3<Float>(-0.18, 0.01, -0.165)
        let end = DiceCup.interiorCenters[0]
        XCTAssertEqual(CupLoadingAnimation.position(from: start, to: end, progress: -1), start)
        XCTAssertLessThan(simd_distance(CupLoadingAnimation.position(from: start, to: end, progress: 2), end), 0.000001)
        for boundary in [1.0 / 3, 2.0 / 3] {
            let before = CupLoadingAnimation.position(from: start, to: end, progress: boundary - 0.00001)
            let after = CupLoadingAnimation.position(from: start, to: end, progress: boundary + 0.00001)
            XCTAssertLessThan(simd_distance(before, after), 0.00001)
        }
    }

    func testColdStartAndLongFrameStillPresentVisibleLoadingDice() {
        for _ in 0..<2 {
            let game = makeReadyGame()
            game.root.addChild(game.cup.entity)
            game.cup.entity.position = [0.18, 0, 0.165]
            let die = game.dice[0]
            game.root.addChild(die.entity)
            die.entity.position = [0, 0.01, 0]
            let animation = CupLoadingAnimation(root: game.root, cup: game.cup, dice: game.dice)
            animation.prepare([die]) // No previous render callback or snapshot history.
            func visuals() -> [Entity] { game.root.children.filter { $0.name == "Cup loading visual" } }
            XCTAssertEqual(visuals().count, 1)
            XCTAssertTrue(visuals()[0].isEnabledInHierarchy)
            XCTAssertEqual(die.entity.components[OpacityComponent.self]?.opacity, 0)
            game.tabletopGame.withCurrentSnapshot { animation.update(deltaTime: 1.0 / 60, snapshot: $0) }
            XCTAssertEqual(visuals().count, 1, "Wait for queued reparenting instead of discarding the effect")
            game.tabletopGame.addAction(.moveEquipment(matching: die.id, childOf: .cupID))
            settleGame(game)
            game.tabletopGame.withCurrentSnapshot { animation.update(deltaTime: 5, snapshot: $0) }
            XCTAssertEqual(visuals().count, 1, "A suspended scene must not skip the whole animation")
            for _ in 0..<60 {
                game.tabletopGame.withCurrentSnapshot { animation.update(deltaTime: 1.0 / 60, snapshot: $0) }
            }
            XCTAssertTrue(visuals().isEmpty)
            XCTAssertNil(die.entity.components[OpacityComponent.self])
        }
    }

    func testVisualCopyExcludesHiddenStateAndCancelRestoresOriginalOpacity() {
        let game = makeReadyGame()
        let die = game.dice[0]
        let hiddenMesh = ModelEntity(mesh: .generateBox(size: 0.02), materials: [SimpleMaterial()])
        hiddenMesh.isEnabled = false
        hiddenMesh.components.set(OpacityComponent(opacity: 0))
        hiddenMesh.components.set(InputTargetComponent())
        let copy = CupLoadingAnimation.makeVisualCopy(of: hiddenMesh)
        XCTAssertTrue(copy.isEnabled)
        XCTAssertNotNil(copy.components[ModelComponent.self])
        XCTAssertNil(copy.components[OpacityComponent.self])
        XCTAssertNil(copy.components[InputTargetComponent.self])
        die.entity.components.set(OpacityComponent(opacity: 0.8))
        let animation = CupLoadingAnimation(root: game.root, cup: game.cup, dice: game.dice)
        animation.prepare([die])
        animation.cancel()
        XCTAssertEqual(die.entity.components[OpacityComponent.self]?.opacity, 0.8)
        XCTAssertFalse(game.root.children.contains { $0.name == "Cup loading visual" })
    }

    func testAvailabilityGlowStopsImmediatelyAndRespectsReduceMotion() {
        let cup = DiceCup()
        cup.updateAvailabilityGlow(isAvailable: true, deltaTime: 0, reduceMotion: false)
        let initial = cup.availabilityGlowIntensity
        for _ in 0..<54 { cup.updateAvailabilityGlow(isAvailable: true, deltaTime: 1.0 / 60, reduceMotion: false) }
        XCTAssertGreaterThan(cup.availabilityGlowIntensity, initial + 0.02)
        cup.updateAvailabilityGlow(isAvailable: false, deltaTime: 0)
        XCTAssertEqual(cup.availabilityGlowIntensity, 0)
        for _ in 0..<120 {
            cup.updateAvailabilityGlow(isAvailable: true, deltaTime: 1.0 / 60, reduceMotion: true)
            XCTAssertEqual(cup.availabilityGlowIntensity, 0.025)
        }
        cup.updateAvailabilityGlow(isAvailable: false, deltaTime: 0)
        XCTAssertEqual(cup.availabilityGlowIntensity, 0)
    }

}
