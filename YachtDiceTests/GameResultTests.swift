import XCTest
import TabletopKit
@testable import YachtDice

@MainActor
final class GameResultTests: XCTestCase {
    private func result(_ totals: [Int], localSeat: Int?) -> YachtGameResult {
        .init(scores: totals.enumerated().map { .init(seat: $0.offset, name: "P\($0.offset)", total: $0.element) },
              localSeat: localSeat)
    }

    func testSoloShowsFinalScoreWithoutWinOrLoss() {
        let result = result([217], localSeat: 0)
        XCTAssertEqual(result.outcome, .solo)
        XCTAssertEqual(result.localStanding?.score, 217)
        XCTAssertFalse(result.isMultiplayer)
    }

    func testWinnerAndLoserAreRelativeToLocalSeat() {
        XCTAssertEqual(result([150, 250, 190], localSeat: 1).outcome, .win)
        let loser = result([150, 250, 190], localSeat: 2)
        XCTAssertEqual(loser.outcome, .loss)
        XCTAssertEqual(loser.localStanding?.rank, 2)
        XCTAssertEqual(loser.standings.map(\.seat), [1, 2, 0])
    }

    func testTiesUseCompetitionRanksAndSharedVictory() {
        let tied = result([240, 180, 240, 90], localSeat: 2)
        XCTAssertEqual(tied.outcome, .tiedWin)
        XCTAssertEqual(tied.standings.map(\.rank), [1, 1, 3, 4])
        XCTAssertEqual(tied.localStanding?.rankLabel, L10n.tr("result.tiedRank", 1))
        let second = result([240, 180, 180, 90], localSeat: 2)
        XCTAssertEqual(second.outcome, .loss)
        XCTAssertEqual(second.localStanding?.rankLabel, L10n.tr("result.tiedRank", 2))
    }

    func testHotSeatShowsOverviewWithoutClaimingOnePlayerIsMe() {
        let result = result([190, 210], localSeat: nil)
        XCTAssertEqual(result.outcome, .overview)
        XCTAssertNil(result.localStanding)
    }

    func testResultRestartClearsImmediatelyAndWorksAgainNextGame() {
        let game = makeReadyGame()
        for round in 0..<2 {
            for category in YachtCategory.allCases {
                let id = TabletopInteraction.Identifier(200 + round * 20 + category.counterIndex)
                XCTAssertTrue(game.beginCupRoll(for: id))
                settleGame(game)
                game.finishRoll(for: id)
                settleGame(game)
                XCTAssertTrue(game.commitScore(for: category))
                settleGame(game)
            }
            XCTAssertNotNil(game.completedResult)
            XCTAssertTrue(game.canStartNewGame)
            XCTAssertTrue(game.startNewGame())
            XCTAssertNil(game.completedResult)
            XCTAssertFalse(game.canStartNewGame)
            XCTAssertFalse(game.canStartRoll)
            XCTAssertFalse(game.startNewGame())
            // A refresh before the render loop processes NewGame must not reopen
            // the previous result or permit a roll using the old score sheet.
            game.refresh()
            XCTAssertNil(game.completedResult)
            settleGame(game)
            XCTAssertTrue(game.canStartNewGame)
            XCTAssertTrue(game.canStartRoll)
            XCTAssertEqual(game.rollCount, 0)
            XCTAssertTrue(game.scoreSheets.values.allSatisfy { $0.entries.isEmpty })
        }
    }

    func testResultWaitsForEveryoneAndPersistsUntilSharedRestart() {
        let game = makeReadyGame()
        game.setHotSeatPlayerCount(2)
        settleGame(game)
        for category in YachtCategory.allCases {
            for _ in 0..<2 {
                XCTAssertNil(game.completedResult)
                let id = TabletopInteraction.Identifier(category.counterIndex * 2 + game.turnSeat! + 1)
                XCTAssertTrue(game.beginCupRoll(for: id))
                settleGame(game)
                game.finishRoll(for: id)
                settleGame(game)
                XCTAssertTrue(game.commitScore(for: category))
                settleGame(game)
            }
        }
        let result = try! XCTUnwrap(game.completedResult)
        XCTAssertEqual(result.standings.count, 2)
        XCTAssertEqual(result.standings.map(\.score), game.occupiedSeats.map { game.scoreSheet(forSeat: $0).totalScore }.sorted(by: >))
        game.refresh()
        XCTAssertEqual(game.completedResult?.id, result.id)
        // Incoming restart uses the same shared action as another participant.
        game.tabletopGame.addAction(NewGameAction(firstSeat: 0))
        settleGame(game)
        XCTAssertNil(game.completedResult)
        XCTAssertTrue(game.canStartRoll)
    }
}
