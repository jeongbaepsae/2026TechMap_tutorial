/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
The main Yacht Dice game view.
*/
import Foundation
import SwiftUI
import RealityKit
import TabletopKit
internal import Spatial
import simd

struct ContentView: View {
    @Environment(YachtGame.self) private var game
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow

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
        .simultaneousGesture(
            SpatialTapGesture().targetedToAnyEntity().onEnded { value in
                game.toggleHold(tappedEntity: value.entity)
            }
        )
        .tabletopGame(
            game.tabletopGame,
            parent: game.root
        ) { initialInteractionValue in
            game.makeInteraction(for: initialInteractionValue)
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
                onShowResult: { showResult() },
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
            contentAlignment: .bottom
        ) {
            VStack(spacing: 10) {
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
                Divider()
                CupControlsView()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(width: 420)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--results-smoke") || ProcessInfo.processInfo.arguments.contains("--results-solo-smoke") {
                    FileHandle.standardOutput.write(Data("RESULTS_PANEL_SIZE \(size)\n".utf8))
                }
                #endif
            }
            .glassBackgroundEffect()
            // Align the panel's bottom to the volume's front-bottom edge.
            // Leave the system move/close controls immediately below it unobstructed.
            .padding(.bottom, 16)
        }
        #if DEBUG
        .ornament(
            attachmentAnchor: .scene(.top),
            contentAlignment: .bottom
        ) {
            HotSeatTestView(
                playerCount: game.hotSeatPlayerCount,
                isEnabled: !game.isRolling && !game.sharePlay.hasSession && !game.sharePlay.isStarting,
                onSelect: { count in
                    pickedSeat = nil
                    game.setHotSeatPlayerCount(count)
                }
            )
        }
        #endif
        .onChange(of: game.completedResult?.id, initial: true) { _, resultID in
            if resultID != nil { showResult() }
            else { dismissWindow(id: GameWindow.resultID) }
        }
        .onAppear {
            dismissWindow(id: GameWindow.launchID)
            #if DEBUG
            FileHandle.standardOutput.write(Data("GAME_WINDOW_READY\n".utf8))
            #endif
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--results-smoke") || ProcessInfo.processInfo.arguments.contains("--results-solo-smoke") {
                try? await Task.sleep(for: .seconds(1))
                await ResultsPresentationSmoke.run(game: game)
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--shareplay-smoke") {
                try? await Task.sleep(for: .seconds(1))
                await SharePlaySmokeTest.run(game: game)
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--layout-smoke") {
                try? await Task.sleep(for: .seconds(2))
                FileHandle.standardOutput.write(Data("LAYOUT_ROOT \(game.root.transform) bounds=\(game.root.visualBounds(relativeTo: nil)) enabled=\(game.root.isEnabledInHierarchy) children=\(game.root.children.count)\n".utf8))
                @MainActor func logFelt(_ entity: Entity) {
                    if let model = entity.components[ModelComponent.self] {
                        for material in model.materials {
                            if let felt = material as? PhysicallyBasedMaterial, felt.name == "Red_Felt" {
                                FileHandle.standardOutput.write(Data("LAYOUT_FELT \(entity.name) tint=\(felt.baseColor.tint)\n".utf8))
                            }
                        }
                    }
                    for child in entity.children { logFelt(child) }
                }
                logFelt(game.root)
                for entity in game.root.children {
                    FileHandle.standardOutput.write(Data("LAYOUT_CHILD \(entity.name) position=\(entity.position) bounds=\(entity.visualBounds(relativeTo: game.root)) enabled=\(entity.isEnabledInHierarchy)\n".utf8))
                }
            }
            // Repeatable simulator smoke test; results still come from real dice physics.
            if ProcessInfo.processInfo.arguments.contains("--mode-cycle-smoke") {
                try? await Task.sleep(for: .seconds(1))
                let original = game.root.transform
                for cycle in 1...3 {
                    let result = await openImmersiveSpace(id: "HandTable")
                    guard case .opened = result else {
                        FileHandle.standardOutput.write(Data("MODE_SMOKE_FAILED_OPEN\n".utf8)); return
                    }
                    game.immersiveActive = true
                    try? await Task.sleep(for: .seconds(1))
                    let connected = game.root.transformMatrix(relativeTo: .immersiveSpace) != nil
                    await dismissImmersiveSpace()
                    game.immersiveActive = false
                    try? await Task.sleep(for: .seconds(1))
                    let stable = game.root.transform == original
                    FileHandle.standardOutput.write(Data("MODE_SMOKE_CYCLE \(cycle) stable=\(stable) connected=\(connected)\n".utf8))
                }
                game.playCupDemo()
            } else if ProcessInfo.processInfo.arguments.contains("--rack-demo") {
                try? await Task.sleep(for: .seconds(1))
                game.playCupDemo()
                try? await Task.sleep(for: .seconds(8))
                guard game.canToggleHold else { return }
                game.toggleHold(tappedEntity: game.dice[0].entity)
                game.toggleHold(tappedEntity: game.dice[1].entity)
                try? await Task.sleep(for: .seconds(1))
                for die in game.dice.prefix(2) {
                    let rotation = Rotation3D(simd_quatd(vector: SIMD4<Double>(die.entity.orientation(relativeTo: game.root).vector)))
                    let face = die.tossableRepresentation.face(for: rotation)
                    let shown = die.faceMap.value(for: face) ?? -1
                    let expected = game.lastRollResults[die.id.rawValue - 1001]
                    FileHandle.standardOutput.write(Data("RACK_POSE \(die.id.rawValue) \(die.entity.position(relativeTo: game.root)) face=\(shown) expected=\(expected)\n".utf8))
                }
            } else if ProcessInfo.processInfo.arguments.contains("--hand-space-demo") {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1))
                    game.immersiveTransitioning = true
                    game.cancelForSceneChange()
                    let result = await openImmersiveSpace(id: "HandTable")
                    if case .opened = result { game.immersiveActive = true }
                    game.immersiveTransitioning = false
                    try? await Task.sleep(for: .seconds(2))
                    if game.immersiveActive { game.playCupDemo() }
                }
            } else if ProcessInfo.processInfo.arguments.contains("--cup-release-demo") {
                try? await Task.sleep(for: .seconds(1))
                await CupSmokeTest.run(game: game, releaseWhenReady: true)
            } else if ProcessInfo.processInfo.arguments.contains("--hand-input-demo") {
                try? await Task.sleep(for: .seconds(1))
                await CupSmokeTest.run(game: game)
            } else if ProcessInfo.processInfo.arguments.contains("--cup-demo") || ProcessInfo.processInfo.arguments.contains("--cup-handoff-demo") {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                game.playCupDemo()
            }
            #endif
        }
    }
    private var turnTitle: String? {
        guard game.isMultiplayer, !game.isGameFinished, let turnSeat = game.turnSeat else {
            return nil
        }
        return game.isLocalTurn && !game.isHotSeat ? "Your turn" : "\(game.playerName(forSeat: turnSeat))'s turn"
    }

    private func showResult() {
        openWindow(id: GameWindow.resultID, value: GameWindow.resultValue)
    }

}

#Preview(windowStyle: .volumetric) {
    @Previewable @State var game = YachtGame()

    ContentView()
        .environment(game)
}
