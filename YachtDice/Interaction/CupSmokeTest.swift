#if DEBUG
import Foundation
import RealityKit
import TabletopKit

/// Simulator integration checks through the real hand-input delegate path.
@MainActor
enum CupSmokeTest {
    static func run(game: YachtGame, releaseWhenReady: Bool = false) async {
        func log(_ message: String) { FileHandle.standardOutput.write(Data("HAND_SMOKE_\(message)\n".utf8)) }
        func sample(_ elapsed: Double) -> CupHandSample {
            .init(pose: CupInteraction.demoPose(elapsed: elapsed, dock: game.cupDock.pose), time: ProcessInfo.processInfo.systemUptime, isGripping: true)
        }
        guard game.startHandCup(sample: sample(0)) else { log("FAILED_START"); return }
        let start = ProcessInfo.processInfo.systemUptime
        var released = false
        while ProcessInfo.processInfo.systemUptime - start < 6.5 {
            guard !Task.isCancelled else { return }
            if releaseWhenReady && game.cupPhase == .ready && !released {
                game.releaseHandCup()
                released = true
            }
            if game.cupInputSource == .hand && !released { game.handCupSample = sample(ProcessInfo.processInfo.systemUptime - start) }
            try? await Task.sleep(for: .milliseconds(16))
        }
        guard game.rollCount == 1, game.lastRollResults.count == 5 else { log("FAILED_ROLL \(game.rollCount)"); return }
        game.toggleHold(at: 0)
        let holdDeadline = ProcessInfo.processInfo.systemUptime + 2
        while (!game.canStartRoll || game.heldDieIndices != [0]) && ProcessInfo.processInfo.systemUptime < holdDeadline {
            try? await Task.sleep(for: .milliseconds(16))
        }
        guard game.canStartRoll, game.heldDieIndices == [0] else { log("FAILED_HOLD"); return }
        let held = game.lastRollResults[0]
        guard game.startHandCup(sample: sample(0)) else { log("FAILED_SECOND_START"); return }
        try? await Task.sleep(for: .milliseconds(100))
        game.interruptCupInput()
        try? await Task.sleep(for: .milliseconds(500))
        guard game.rollCount == 1, game.canStartRoll else { log("FAILED_CANCEL"); return }
        var allOnTable = true
        game.tabletopGame.withCurrentSnapshot { snapshot in
            allOnTable = game.dice.allSatisfy { snapshot.state(for: $0).parentID == (game.isHeld($0) ? .holdRackID : .tableID) }
        }
        guard allOnTable, game.lastRollResults[0] == held, game.heldDieIndices == [0] else { log("FAILED_RESTORE"); return }
        guard game.startHandCup(sample: sample(0)) else { log("FAILED_RESTART_START"); return }
        try? await Task.sleep(for: .milliseconds(100))
        game.startNewGame()
        try? await Task.sleep(for: .milliseconds(500))
        guard game.canStartRoll, game.rollCount == 0, game.handCupSample == nil else { log("FAILED_RESTART"); return }
        guard !game.root.children.contains(where: { $0.name == "Cup loading visual" }),
              game.dice.allSatisfy({ ($0.entity.components[OpacityComponent.self]?.opacity ?? 1) == 1 }) else {
            log("FAILED_LOADING_VISUAL_CLEANUP"); return
        }
        log("PASSED roll/cancel/hold/restart releaseWhenReady=\(releaseWhenReady)")
    }
}
#endif
