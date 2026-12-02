import TabletopKit
@testable import YachtDice

/// Tests have no RealityView render loop for queued seat claims and shared actions.
@MainActor
func settleGame(_ game: YachtGame) {
    for _ in 0..<3 {
        game.tabletopGame.update(deltaTime: 1.0 / 60)
        game.refresh()
    }
}

@MainActor
func makeReadyGame() -> YachtGame {
    let game = YachtGame()
    settleGame(game)
    return game
}
