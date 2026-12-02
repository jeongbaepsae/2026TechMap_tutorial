import XCTest
import TabletopKit
import RealityKit
@testable import YachtDice

@MainActor
final class HoldRackTests: XCTestCase {
    private func readyGame() -> YachtGame {
        let game = makeReadyGame()
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        XCTAssertTrue(game.beginRoll(for: .init(1), controlling: game.dice[0]))
        settleGame(game)
        game.finishRoll(for: .init(1))
        settleGame(game)
        return game
    }

    func testHoldMovesToRackAndReleaseRestoresPoseAndFace() {
        let game = readyGame()
        let die = game.dice[0]
        var original = die.initialState
        game.tabletopGame.withCurrentSnapshot { original = $0.state(for: die) }
        game.toggleHold(at: 0)
        settleGame(game)
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.tabletopGame.withCurrentSnapshot {
            XCTAssertEqual($0.state(for: die).parentID, .holdRackID)
            XCTAssertEqual($0.state(for: die).rawValue, original.rawValue)
        }
        XCTAssertFalse(game.rollableDice.contains { $0.id == die.id })
        game.toggleHold(at: 0)
        settleGame(game)
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.tabletopGame.withCurrentSnapshot {
            let restored = $0.state(for: die)
            XCTAssertEqual(restored.parentID, .tableID)
            XCTAssertEqual(restored.rawValue, original.rawValue)
            XCTAssertEqual(restored.pose.position.x, original.pose.position.x, accuracy: 0.000001)
            XCTAssertEqual(restored.pose.position.z, original.pose.position.z, accuracy: 0.000001)
        }
    }

    func testTappingDieMeshTogglesPocketWithoutRolling() {
        let game = readyGame()
        let die = game.dice[0]
        let meshHit = Entity()
        die.entity.addChild(meshHit)
        let results = game.lastRollResults
        game.toggleHold(tappedEntity: meshHit)
        settleGame(game)
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        XCTAssertTrue(game.isHeld(die))
        game.tabletopGame.withCurrentSnapshot { XCTAssertEqual($0.state(for: die).parentID, .holdRackID) }
        game.toggleHold(tappedEntity: meshHit)
        settleGame(game)
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        XCTAssertFalse(game.isHeld(die))
        game.tabletopGame.withCurrentSnapshot { XCTAssertEqual($0.state(for: die).parentID, .tableID) }
        XCTAssertEqual(game.rollCount, 1)
        XCTAssertEqual(game.lastRollResults, results)
    }

    func testDieTapsIgnoreOtherEquipmentAndActiveRolls() {
        let game = readyGame()
        game.toggleHold(tappedEntity: game.cup.entity)
        settleGame(game)
        XCTAssertTrue(game.heldDieIDs.isEmpty)
        XCTAssertTrue(game.beginCupRoll(for: .init(2)))
        settleGame(game)
        game.toggleHold(tappedEntity: game.dice[0].entity)
        settleGame(game)
        XCTAssertTrue(game.heldDieIDs.isEmpty)
        XCTAssertTrue(game.ownsRoll(.init(2)))
    }

    func testFiveHoldsHaveDistinctPocketsAndScoreCommitReturnsThem() {
        let game = readyGame()
        for index in 0..<5 { game.toggleHold(at: index) }
        settleGame(game)
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        XCTAssertEqual(Set(game.dice.map { HoldRack.slotX(for: $0.id) }).count, 5)
        XCTAssertFalse(game.canStartRoll)
        game.tabletopGame.withCurrentSnapshot {
            for die in game.dice { XCTAssertEqual($0.state(for: die).parentID, .holdRackID) }
        }
        XCTAssertTrue(game.commitScore(for: .choice))
        settleGame(game)
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.tabletopGame.withCurrentSnapshot {
            for die in game.dice { XCTAssertEqual($0.state(for: die).parentID, .tableID) }
        }
        XCTAssertTrue(game.heldDieIDs.isEmpty)
    }

    func testRestartAfterHoldUsesInitialPoseInsteadOfSavedThrowPose() {
        let game = readyGame()
        let die = game.dice[0]
        game.tabletopGame.addAction(.updateEquipment(die, pose: .init(position: .init(x: 0.03, z: 0.025), rotation: .zero)))
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.toggleHold(at: 0)
        settleGame(game)
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.startNewGame()
        settleGame(game)
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.tabletopGame.withCurrentSnapshot {
            XCTAssertEqual($0.state(for: die).parentID, .tableID)
            XCTAssertEqual($0.state(for: die).pose.position.x, die.initialState.pose.position.x, accuracy: 0.000001)
        }
    }
}
