/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
The main Yacht Dice game view.
*/
import SwiftUI
import RealityKit
import TabletopKit

struct ContentView: View {
    @Environment(YachtGame.self) private var game

    // The player whose sheet is shown. nil follows whoever's turn it is.
    @State private var pickedSeat: Int?

    private var shownSeat: Int {
        pickedSeat ?? game.turnSeat ?? game.localSeat ?? 0
    }

    var body: some View {
        GeometryReader3D { proxy3D in
            RealityView { (content: inout RealityViewContent) in
                content.entities.append(game.root)
                game.repositionTable(
                    content: content,
                    proxy: proxy3D
                )
            } update: { content in
                game.repositionTable(
                    content: content,
                    proxy: proxy3D
                )
            }
        }
        .tabletopGame(
            game.tabletopGame,
            parent: game.root
        ) { initialInteractionValue in
            DiceInteraction(
                game: game,
                initialInteractionValue: initialInteractionValue
            )
        }
        .ornament(
            attachmentAnchor: .scene(.bottomBack),
            contentAlignment: .bottom
        ) {
            YachtScoreSheetView(
                scoreSheet: game.scoreSheet(forSeat: shownSeat),
                // The roll on the table belongs to the player whose turn it is.
                previews: shownSeat == game.turnSeat ? game.yachtScorePreviews : [:],
                canCommitScore: shownSeat == game.localSeat && game.canCommitScore,
                title: game.isMultiplayer
                    ? "\(game.playerName(forSeat: shownSeat)) · Score Sheet"
                    : "Yacht Score Sheet",
                players: game.occupiedSeats.map { seat in
                    ScoreSheetPlayer(
                        seat: seat,
                        name: game.playerName(forSeat: seat),
                        totalScore: game.scoreSheet(forSeat: seat).totalScore,
                        isTurn: seat == game.turnSeat && !game.isGameFinished,
                        isShown: seat == shownSeat
                    )
                },
                isGameFinished: game.isGameFinished,
                finishMessage: finishMessage,
                onSelectPlayer: { seat in
                    pickedSeat = seat == game.turnSeat ? nil : seat
                },
                onSelectCategory: { category in
                    game.commitScore(for: category)
                },
                onStartNewGame: {
                    game.startNewGame()
                }
            )
        }
        .ornament(
            attachmentAnchor: .scene(.bottomFront),
            contentAlignment: .top
        ) {
            DiceResultsView(
                results: game.lastRollResults,
                totalScore: game.lastRollScore,
                heldIndices: game.heldDieIndices,
                canSelectDice: game.canToggleHold,
                rollCount: game.rollCount,
                maximumRollCount: YachtGame.maximumRollCount,
                isRolling: game.isRolling,
                isGameFinished: game.isGameFinished,
                turnTitle: turnTitle,
                onTapDie: { index in
                    game.toggleHold(at: index)
                }
            )
        }
        #if DEBUG
        .ornament(
            attachmentAnchor: .scene(.top),
            contentAlignment: .bottom
        ) {
            HotSeatTestView(
                playerCount: game.hotSeatPlayerCount,
                isEnabled: !game.isRolling,
                onSelect: { count in
                    pickedSeat = nil
                    game.setHotSeatPlayerCount(count)
                }
            )
        }
        #endif
    }

    private var turnTitle: String? {
        guard game.isMultiplayer, !game.isGameFinished, let turnSeat = game.turnSeat else {
            return nil
        }
        return game.isLocalTurn && !game.isHotSeat ? "Your turn" : "\(game.playerName(forSeat: turnSeat))'s turn"
    }

    private var finishMessage: String {
        guard game.isMultiplayer else {
            return "Final Score: \(game.localScoreSheet.totalScore)"
        }
        let winners = game.winningSeats
        let best = winners.first.map { game.scoreSheet(forSeat: $0).totalScore } ?? 0
        if winners.count > 1 {
            return "Tie at \(best)!"
        }
        if winners.first == game.localSeat && !game.isHotSeat {
            return "You win with \(best)!"
        }
        return "\(winners.first.map { game.playerName(forSeat: $0) } ?? "") wins with \(best)"
    }
}

#Preview(windowStyle: .volumetric) {
    @Previewable @State var game = YachtGame()

    ContentView()
        .environment(game)
}
