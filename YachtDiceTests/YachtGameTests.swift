import XCTest
import TabletopKit
@testable import YachtDice

@MainActor
final class YachtGameTests: XCTestCase {
    func testRejectedInteractionCannotUnlockAnActiveRoll() {
        let game = makeReadyGame()
        completeRoll(game, id: 1)
        game.toggleHold(at: 0)
        settleGame(game)

        XCTAssertTrue(game.beginRoll(for: .init(2), controlling: game.dice[1]))
        settleGame(game)
        XCTAssertFalse(game.beginRoll(for: .init(3), controlling: game.dice[0]))
        game.cancelRoll(for: .init(3))
        settleGame(game)
        game.finishRoll(for: .init(3))
        settleGame(game)

        XCTAssertTrue(game.ownsRoll(.init(2)))
        XCTAssertTrue(game.isRolling)
        XCTAssertFalse(game.canToggleHold)
        XCTAssertFalse(game.canCommitScore)
        XCTAssertFalse(game.commitScore(for: .choice))
        XCTAssertEqual(game.rollCount, 1)

        game.finishRoll(for: .init(2))
        settleGame(game)
        XCTAssertFalse(game.isRolling)
        XCTAssertEqual(game.rollCount, 2)
        XCTAssertTrue(game.canCommitScore)
    }

    func testHeldDieAndAllHeldDiceCannotStartARoll() {
        let game = makeReadyGame()
        completeRoll(game, id: 1)
        game.toggleHold(at: 0)
        settleGame(game)
        XCTAssertFalse(game.beginRoll(for: .init(2), controlling: game.dice[0]))
        XCTAssertFalse(game.isRolling)

        for index in 1..<5 { game.toggleHold(at: index) }
        settleGame(game)
        XCTAssertFalse(game.canStartRoll)
        XCTAssertFalse(game.beginRoll(for: .init(3), controlling: game.dice[1]))
        XCTAssertTrue(game.canCommitScore)
    }

    func testCancellationDoesNotConsumeARoll() {
        let game = makeReadyGame()
        XCTAssertTrue(game.beginRoll(for: .init(1), controlling: game.dice[0]))
        settleGame(game)
        game.cancelRoll(for: .init(1))
        settleGame(game)
        game.finishRoll(for: .init(1))
        settleGame(game)
        XCTAssertFalse(game.isRolling)
        XCTAssertEqual(game.rollCount, 0)
        XCTAssertTrue(game.lastRollResults.isEmpty)
        XCTAssertTrue(game.canStartRoll)
    }

    func testDuplicateCompletionAndRollLimit() {
        let game = makeReadyGame()
        completeRoll(game, id: 1)
        game.finishRoll(for: .init(1))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 1)
        completeRoll(game, id: 2)
        completeRoll(game, id: 3)
        XCTAssertFalse(game.beginRoll(for: .init(4), controlling: game.dice[0]))
        XCTAssertEqual(game.rollCount, 3)
        XCTAssertTrue(game.commitScore(for: .choice))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 0)
        XCTAssertTrue(game.canStartRoll)
    }

    func testRestartDuringRollClearsScoresHoldsAndResults() {
        let game = makeReadyGame()
        completeRoll(game, id: 1)
        XCTAssertTrue(game.commitScore(for: .choice))
        settleGame(game)
        completeRoll(game, id: 2)
        game.toggleHold(at: 0)
        settleGame(game)
        XCTAssertTrue(game.beginRoll(for: .init(3), controlling: game.dice[1]))
        settleGame(game)

        game.startNewGame()
        settleGame(game)

        XCTAssertTrue(game.scoreSheet.entries.isEmpty)
        XCTAssertEqual(game.scoreSheet.totalScore, 0)
        XCTAssertTrue(game.heldDieIDs.isEmpty)
        XCTAssertTrue(game.lastRollResults.isEmpty)
        XCTAssertEqual(game.rollCount, 0)
        XCTAssertFalse(game.isRolling)
        XCTAssertFalse(game.canCommitScore)
        XCTAssertTrue(game.canStartRoll)
    }

    func testOldCallbacksCannotChangeNewGameOrUnlockNewRoll() {
        let game = makeReadyGame()
        XCTAssertTrue(game.beginRoll(for: .init(1), controlling: game.dice[0]))
        settleGame(game)
        game.startNewGame()
        settleGame(game)
        game.finishRoll(for: .init(1))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 0)
        XCTAssertTrue(game.lastRollResults.isEmpty)

        XCTAssertTrue(game.beginRoll(for: .init(2), controlling: game.dice[0]))
        settleGame(game)
        game.cancelRoll(for: .init(1))
        settleGame(game)
        game.finishRoll(for: .init(1))
        settleGame(game)
        XCTAssertTrue(game.ownsRoll(.init(2)))
        XCTAssertEqual(game.rollCount, 0)
        game.finishRoll(for: .init(2))
        settleGame(game)
        XCTAssertEqual(game.rollCount, 1)
    }

    func testRestartRestoresDieHierarchyPosesAndFaces() {
        let game = makeReadyGame()
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        let die = game.dice[1]
        var changedState = die.initialState
        changedState.rawValue = TossableRepresentation.CubeFace.f.rawValue
        changedState.pose = .init(position: .init(x: 0.2, z: 0.1), rotation: .zero)
        game.tabletopGame.addAction(.updateEquipment(die, state: changedState))
        game.tabletopGame.addAction(.moveEquipment(matching: die.id, childOf: game.dice[0].id))
        // This test game has no RealityView to advance TabletopKit automatically.
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.tabletopGame.withCurrentSnapshot { snapshot in
            XCTAssertEqual(snapshot.state(for: die).parentID, game.dice[0].id)
            XCTAssertEqual(snapshot.state(for: die).rawValue, changedState.rawValue)
        }

        game.startNewGame()
        settleGame(game)

        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.tabletopGame.withCurrentSnapshot { snapshot in
            for die in game.dice {
                let state = snapshot.state(for: die)
                XCTAssertEqual(state.parentID, .tableID)
                XCTAssertEqual(state.rawValue, die.initialState.rawValue)
                XCTAssertNil(state.lockedBy)
                // TabletopKit stores poses with Float precision internally.
                XCTAssertEqual(state.pose.position.x, die.initialState.pose.position.x, accuracy: 0.000001)
                XCTAssertEqual(state.pose.position.z, die.initialState.pose.position.z, accuracy: 0.000001)
                XCTAssertEqual(state.pose.rotation.radians, die.initialState.pose.rotation.radians, accuracy: 0.000001)
            }
        }
    }

    func testCompletedGameCanRestart() {
        let game = makeReadyGame()
        for (index, category) in YachtCategory.allCases.enumerated() {
            completeRoll(game, id: index + 1)
            XCTAssertTrue(game.commitScore(for: category))
            settleGame(game)
        }
        XCTAssertTrue(game.isGameFinished)
        XCTAssertFalse(game.canStartRoll)

        game.startNewGame()
        settleGame(game)
        XCTAssertFalse(game.isGameFinished)
        XCTAssertTrue(game.scoreSheet.entries.isEmpty)
        XCTAssertTrue(game.canStartRoll)
    }

    private func completeRoll(_ game: YachtGame, id: Int) {
        let interactionID = TabletopInteraction.Identifier(id)
        XCTAssertTrue(game.beginRoll(for: interactionID, controlling: game.dice[0]))
        settleGame(game)
        game.finishRoll(for: interactionID)
        settleGame(game)
    }
}
