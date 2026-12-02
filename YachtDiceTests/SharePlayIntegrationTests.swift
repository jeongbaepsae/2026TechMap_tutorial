import XCTest
import TabletopKit
@testable import YachtDice

@MainActor
final class SharePlayIntegrationTests: XCTestCase {
    private func settledGame() -> YachtGame {
        let game = makeReadyGame()
        settle(game)
        return game
    }
    private func settle(_ game: YachtGame) {
        for _ in 0..<3 {
            game.tabletopGame.update(deltaTime: 1.0 / 60)
            game.refresh()
        }
    }
    private func roll(_ game: YachtGame, id: Int) {
        XCTAssertTrue(game.beginCupRoll(for: .init(id)))
        settle(game)
        game.finishRoll(for: .init(id))
        settle(game)
    }

    func testHotSeatKeepsSeparateScoresAndReleasesPocketsOnTurnChange() {
        let game = settledGame()
        game.setHotSeatPlayerCount(2)
        settle(game)
        XCTAssertEqual(game.turnSeat, 0)
        roll(game, id: 1)
        game.toggleHold(at: 0)
        settle(game)
        XCTAssertTrue(game.isHeld(game.dice[0]))
        XCTAssertTrue(game.commitScore(for: .choice))
        settle(game)
        XCTAssertEqual(game.turnSeat, 1)
        XCTAssertEqual(game.scoreSheet(forSeat: 0).entries.count, 1)
        XCTAssertTrue(game.scoreSheet(forSeat: 1).entries.isEmpty)
        XCTAssertTrue(game.heldDieIndices.isEmpty)
        game.tabletopGame.withCurrentSnapshot {
            XCTAssertEqual($0.state(for: game.dice[0]).parentID, .tableID)
        }
        roll(game, id: 2)
        XCTAssertTrue(game.commitScore(for: .choice))
        settle(game)
        XCTAssertEqual(game.turnSeat, 0)
        XCTAssertEqual(game.scoreSheet(forSeat: 1).entries.count, 1)
    }

    func testCupWaitsForQueuedHoldBeforeLoadingDice() {
        let game = settledGame()
        roll(game, id: 1)
        game.toggleHold(at: 0)
        XCTAssertFalse(game.canStartRoll)
        XCTAssertFalse(game.beginCupRoll(for: .init(2)))
        settle(game)
        XCTAssertTrue(game.canStartRoll)
        XCTAssertFalse(game.rollableDice.contains { $0.id == game.dice[0].id })
        game.tabletopGame.withCurrentSnapshot {
            XCTAssertEqual($0.state(for: game.dice[0]).parentID, .holdRackID)
        }
    }

    func testIncomingRestartInvalidatesLocalCupAndLateFinish() {
        let game = settledGame()
        XCTAssertTrue(game.beginCupRoll(for: .init(1)))
        settle(game)
        let generation = game.sharedGeneration
        let seat = game.localSeat!
        game.tabletopGame.addAction(NewGameAction(firstSeat: seat))
        settle(game)
        XCTAssertFalse(game.ownsRoll(.init(1)))
        game.finishRoll(for: .init(1))
        XCTAssertEqual(game.rollCount, 0)
        XCTAssertTrue(game.canStartRoll)
        game.tabletopGame.withCurrentSnapshot {
            XCTAssertFalse(FinishRollAction(seat: seat, generation: generation).validate(snapshot: $0))
        }
    }

    func testIncomingHoldUpdatesBothMaskAndPhysicalPocket() {
        let game = settledGame()
        roll(game, id: 1)
        let seat = game.localSeat!
        let die = game.dice[2]
        game.tabletopGame.addAction(ToggleHoldAction(seat: seat, dieIndex: 2))
        settle(game)
        XCTAssertEqual(game.heldDieIndices, [2])
        game.tabletopGame.withCurrentSnapshot { XCTAssertEqual($0.state(for: die).parentID, .holdRackID) }
        game.tabletopGame.addAction(ToggleHoldAction(seat: seat, dieIndex: 2))
        settle(game)
        XCTAssertTrue(game.heldDieIndices.isEmpty)
        game.tabletopGame.withCurrentSnapshot { XCTAssertEqual($0.state(for: die).parentID, .tableID) }
    }

    func testSharedRollRejectsOtherActionsAndDuplicateCompletion() {
        let game = settledGame()
        roll(game, id: 1)
        XCTAssertTrue(game.beginCupRoll(for: .init(2)))
        settle(game)
        let seat = game.localSeat!
        let generation = game.sharedGeneration
        game.tabletopGame.withCurrentSnapshot {
            XCTAssertFalse(BeginRollAction(seat: seat + 1, generation: generation).validate(snapshot: $0))
            XCTAssertFalse(ToggleHoldAction(seat: seat, dieIndex: 0).validate(snapshot: $0))
            XCTAssertFalse(CommitScoreAction(seat: seat, categoryIndex: 0, score: 0, dice: 0, nextSeat: seat).validate(snapshot: $0))
        }
        game.finishRoll(for: .init(2))
        settle(game)
        game.tabletopGame.withCurrentSnapshot {
            XCTAssertFalse(FinishRollAction(seat: seat, generation: generation).validate(snapshot: $0))
            XCTAssertFalse(ToggleHoldAction(seat: seat, dieIndex: -1).validate(snapshot: $0))
            XCTAssertFalse(ToggleHoldAction(seat: seat, dieIndex: 5).validate(snapshot: $0))
        }
        XCTAssertEqual(game.rollCount, 2)
    }

    func testClosingLocalHandModeDoesNotCancelAnIncomingRoll() {
        let game = settledGame()
        let seat = game.localSeat!
        // An incoming action owns the shared lock, but this device has no cursor.
        game.tabletopGame.addAction(BeginRollAction(seat: seat, generation: game.sharedGeneration))
        settle(game)
        XCTAssertTrue(game.isRolling)
        game.cancelForSceneChange()
        settle(game)
        XCTAssertTrue(game.isRolling)
        XCTAssertEqual(game.sharedRollingSeat, seat)
        game.tabletopGame.addAction(CancelRollAction(seat: seat, generation: game.sharedGeneration))
        settle(game)
        XCTAssertTrue(game.canStartRoll)
    }

    func testRecoveryRejectsStaleGenerationAndTurnWithoutReadingLivePlayers() {
        let game = settledGame()
        let seat = game.localSeat!
        game.tabletopGame.withCurrentSnapshot { snapshot in
            let generation = game.sharedGeneration
            XCTAssertFalse(RecoverTurnAction(nextSeat: seat, generation: generation, previousTurn: seat).validate(snapshot: snapshot))
            XCTAssertFalse(RecoverTurnAction(nextSeat: 4, generation: generation, previousTurn: seat).validate(snapshot: snapshot))
            XCTAssertFalse(RecoverTurnAction(nextSeat: 1, generation: generation - 1, previousTurn: seat).validate(snapshot: snapshot))
            XCTAssertFalse(RecoverTurnAction(nextSeat: 1, generation: generation, previousTurn: -1).validate(snapshot: snapshot))
        }
    }

}
