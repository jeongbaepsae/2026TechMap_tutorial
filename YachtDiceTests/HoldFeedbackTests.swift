import XCTest
import TabletopKit
@testable import YachtDice

@MainActor
final class HoldFeedbackTests: XCTestCase {
    private func rolledGame(feedback: @escaping (Die) -> Void) -> YachtGame {
        let game = YachtGame(playHoldFeedback: feedback)
        settleGame(game)
        XCTAssertTrue(game.beginCupRoll(for: .init(1)))
        settleGame(game)
        game.finishRoll(for: .init(1))
        settleGame(game)
        return game
    }

    func testHoldPlaysOnceReleaseAndRefreshStaySilent() {
        var sounds: [EquipmentIdentifier] = []
        let game = rolledGame { sounds.append($0.id) }
        game.toggleHold(at: 0)
        XCTAssertTrue(sounds.isEmpty)
        settleGame(game)
        XCTAssertEqual(sounds, [game.dice[0].id])
        game.refresh()
        settleGame(game)
        XCTAssertEqual(sounds.count, 1)
        game.toggleHold(at: 0)
        settleGame(game)
        XCTAssertEqual(sounds.count, 1)
        game.toggleHold(tappedEntity: game.dice[0].entity)
        settleGame(game)
        XCTAssertEqual(sounds, [game.dice[0].id, game.dice[0].id])
    }

    func testRejectedHoldsDoNotPlay() {
        var count = 0
        let game = rolledGame { _ in count += 1 }
        game.toggleHold(at: -1)
        game.toggleHold(at: 5)
        XCTAssertTrue(game.beginCupRoll(for: .init(2)))
        settleGame(game)
        game.toggleHold(at: 0)
        // A rejected incoming action must be silent too.
        game.tabletopGame.addAction(ToggleHoldAction(seat: game.localSeat!, dieIndex: 0))
        settleGame(game)
        XCTAssertEqual(count, 0)
    }

    func testIncomingHoldPlaysButRestartDoesNotReplayIt() {
        var sounds: [EquipmentIdentifier] = []
        let game = rolledGame { sounds.append($0.id) }
        game.tabletopGame.addAction(ToggleHoldAction(seat: game.localSeat!, dieIndex: 2))
        settleGame(game)
        XCTAssertEqual(sounds, [game.dice[2].id])
        game.startNewGame()
        settleGame(game)
        XCTAssertEqual(sounds.count, 1)
        XCTAssertTrue(game.heldDieIndices.isEmpty)
    }
}
