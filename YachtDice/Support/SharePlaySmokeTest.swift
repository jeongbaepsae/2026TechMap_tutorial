#if DEBUG
import Foundation

@MainActor
enum SharePlaySmokeTest {
    static func run(game: YachtGame) async {
        func log(_ text: String) { FileHandle.standardOutput.write(Data("SHARED_SMOKE_\(text)\n".utf8)) }
        func waitFor(_ condition: () -> Bool) async -> Bool {
            let deadline = ProcessInfo.processInfo.systemUptime + 12
            while !condition() && ProcessInfo.processInfo.systemUptime < deadline {
                do { try await Task.sleep(for: .milliseconds(20)) } catch { return false }
            }
            return condition()
        }
        let initialGeneration = game.sharedGeneration
        game.setHotSeatPlayerCount(2)
        guard await waitFor({ game.sharedGeneration > initialGeneration && game.turnSeat == 0 && game.canStartRoll }) else { log("FAILED_SETUP"); return }
        game.playCupDemo()
        guard await waitFor({ game.rollCount == 1 && !game.isRolling }) else { log("FAILED_FIRST_ROLL"); return }
        game.toggleHold(at: 0)
        guard await waitFor({ game.heldDieIndices == [0] }) else { log("FAILED_HOLD"); return }
        guard game.commitScore(for: .choice) else { log("FAILED_FIRST_SCORE"); return }
        guard await waitFor({ game.turnSeat == 1 && game.canStartRoll }) else { log("FAILED_TURN"); return }
        guard game.heldDieIndices.isEmpty, game.scoreSheet(forSeat: 0).entries.count == 1,
              game.scoreSheet(forSeat: 1).entries.isEmpty else { log("FAILED_SEPARATE_SHEETS"); return }
        game.playCupDemo()
        guard await waitFor({ game.rollCount == 1 && !game.isRolling }) else { log("FAILED_SECOND_ROLL"); return }
        guard game.commitScore(for: .choice) else { log("FAILED_SECOND_SCORE"); return }
        guard await waitFor({ game.turnSeat == 0 && game.canStartRoll }) else { log("FAILED_RETURN_TURN"); return }
        guard game.scoreSheet(forSeat: 1).entries.count == 1 else { log("FAILED_SECOND_SHEET"); return }
        log("PASSED real_cup_physics/holds/two_players/separate_scores/turn_order")
    }
}
#endif
