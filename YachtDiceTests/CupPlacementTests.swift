import XCTest
import TabletopKit
@testable import YachtDice

@MainActor
final class CupPlacementTests: XCTestCase {
    private var suite: String!
    private var preferences: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        suite = "CupPlacementTests.\(UUID().uuidString)"
        preferences = UserDefaults(suiteName: suite)!
    }

    override func tearDown() async throws {
        preferences.removePersistentDomain(forName: suite)
        try await super.tearDown()
    }

    private func game() -> YachtGame {
        let game = YachtGame(cupPreferences: preferences)
        settleGame(game)
        return game
    }

    private func assertCup(_ game: YachtGame, at dock: CupDock, file: StaticString = #filePath, line: UInt = #line) {
        game.tabletopGame.withCurrentSnapshot { snapshot in
            let pose = snapshot.state(for: game.cup).pose
            XCTAssertEqual(pose.position.x, dock.pose.position.x, accuracy: 0.000001, file: file, line: line)
            XCTAssertEqual(pose.position.z, dock.pose.position.z, accuracy: 0.000001, file: file, line: line)
        }
    }

    func testDefaultRightAndSavedLeftSurviveRelaunch() {
        let first = game()
        XCTAssertEqual(first.cupSide, .right)
        assertCup(first, at: .initial)
        first.setCupSide(.left)
        XCTAssertFalse(first.canStartRoll)
        settleGame(first)
        assertCup(first, at: .init(seat: 0, side: .left))
        XCTAssertTrue(first.canStartRoll)
        let reopened = game()
        XCTAssertEqual(reopened.cupSide, .left)
        assertCup(reopened, at: .init(seat: 0, side: .left))
    }

    func testSelectedSideSurvivesCancelFinishScoreAndRestart() {
        let game = game()
        game.setCupSide(.left)
        settleGame(game)
        let left = CupDock(seat: 0, side: .left)
        XCTAssertTrue(game.beginCupRoll(for: .init(1)))
        settleGame(game)
        game.setCupSide(.right)
        XCTAssertEqual(game.cupSide, .left)
        XCTAssertFalse(game.canChangeCupSide)
        game.cancelRoll(for: .init(1))
        settleGame(game)
        assertCup(game, at: left)
        XCTAssertTrue(game.beginCupRoll(for: .init(2)))
        settleGame(game)
        game.finishRoll(for: .init(2))
        settleGame(game)
        assertCup(game, at: left)
        XCTAssertTrue(game.commitScore(for: .choice))
        settleGame(game)
        assertCup(game, at: left)
        game.startNewGame()
        settleGame(game)
        assertCup(game, at: left)
    }

    func testDockIsCloserToPlayerOnSelectedSideAtEverySeat() {
        for seat in 0..<4 {
            let angle = Double(seat) * .pi / 2
            for side in CupSide.allCases {
                let p = CupDock(seat: seat, side: side).pose.position
                // Project shared coordinates onto this seat's local right vector.
                let localX = p.x * cos(angle) - p.z * sin(angle)
                let localZ = p.x * sin(angle) + p.z * cos(angle)
                XCTAssertEqual(localX, Double(side.rawValue) * 0.18, accuracy: 0.000001)
                XCTAssertEqual(localZ, 0.165, accuracy: 0.000001)
                let seatDistance = hypot(localX, 0.5 - localZ)
                let previousDistance = hypot(localX, 0.5 - 0.015)
                XCTAssertLessThan(seatDistance, previousDistance)
            }
        }
    }

    func testIncomingPlacementIsSharedAndRejectsStaleOrBusyActions() {
        let game = game()
        let seat = game.localSeat!
        let action = SetCupDockAction(seat: seat, generation: game.sharedGeneration,
                                      dock: .init(seat: seat, side: .right))
        game.tabletopGame.withCurrentSnapshot {
            XCTAssertTrue(action.validate(snapshot: $0))
            XCTAssertFalse(SetCupDockAction(seat: seat + 1, generation: game.sharedGeneration, dock: .initial).validate(snapshot: $0))
            XCTAssertFalse(SetCupDockAction(seat: seat, generation: -1, dock: .initial).validate(snapshot: $0))
            XCTAssertFalse(SetCupDockAction(seat: seat, generation: game.sharedGeneration, dock: .init(seat: 4, side: .right)).validate(snapshot: $0))
        }
        XCTAssertTrue(game.beginCupRoll(for: .init(1)))
        settleGame(game)
        game.tabletopGame.withCurrentSnapshot {
            XCTAssertFalse(SetCupDockAction(seat: seat, generation: game.sharedGeneration, dock: .initial).validate(snapshot: $0))
        }
    }

    func testHotSeatKeepsCupOnSamePhysicalSideWhenTurnChanges() {
        let game = game()
        game.setCupSide(.left)
        settleGame(game)
        game.setHotSeatPlayerCount(2)
        settleGame(game)
        XCTAssertTrue(game.beginCupRoll(for: .init(1)))
        settleGame(game)
        game.finishRoll(for: .init(1))
        settleGame(game)
        XCTAssertTrue(game.commitScore(for: .choice))
        settleGame(game)
        XCTAssertEqual(game.turnSeat, 1)
        assertCup(game, at: .init(seat: 0, side: .left))
        XCTAssertTrue(game.canStartRoll)
    }
}
