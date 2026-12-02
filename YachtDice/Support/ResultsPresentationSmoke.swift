#if DEBUG
import Foundation
import TabletopKit

@MainActor
enum ResultsPresentationSmoke {
    static func run(game: YachtGame) async {
        func log(_ message: String) { FileHandle.standardOutput.write(Data("RESULTS_SMOKE_\(message)\n".utf8)) }
        func waitFor(_ condition: () -> Bool) async -> Bool {
            let deadline = ProcessInfo.processInfo.systemUptime + 10
            while !condition() && ProcessInfo.processInfo.systemUptime < deadline {
                do { try await Task.sleep(for: .milliseconds(20)) } catch { return false }
            }
            return condition()
        }
        guard await waitFor({ game.canStartRoll }) else { log("FAILED_SETUP"); return }
        game.handInputIssue = "손 사용을 켜지 못했어요. 다시 시도해 주세요."
        try? await Task.sleep(for: .milliseconds(300))
        game.handInputIssue = nil
        game.playCupDemo()
        guard await waitFor({ game.rollCount == 1 && !game.isRolling }) else { log("FAILED_PHYSICS"); return }
        log("PANEL_STATES idle/error/shaking/ready/pouring/hold")
        let generation = game.sharedGeneration
        game.setHotSeatPlayerCount(ProcessInfo.processInfo.arguments.contains("--results-solo-smoke") ? 1 : 4)
        guard await waitFor({ game.sharedGeneration > generation && game.canStartRoll }) else { log("FAILED_RESET"); return }
        for category in YachtCategory.allCases {
            for _ in 0..<game.occupiedSeats.count {
                let id = TabletopInteraction.Identifier(9000 + category.counterIndex * 4 + game.turnSeat!)
                guard game.beginCupRoll(for: id) else { log("FAILED_BEGIN"); return }
                guard await waitFor({ game.sharedRollingSeat != nil }) else { log("FAILED_LOCK"); return }
                game.finishRoll(for: id)
                guard await waitFor({ game.canCommitScore }) else { log("FAILED_FINISH"); return }
                // Exercise the last-roll instruction before ending each turn.
                if category == YachtCategory.allCases.first {
                    for extra in 1...2 {
                        let extraID = TabletopInteraction.Identifier(10000 + game.turnSeat! * 2 + extra)
                        guard game.beginCupRoll(for: extraID) else { log("FAILED_EXTRA"); return }
                        guard await waitFor({ game.sharedRollingSeat != nil }) else { return }
                        game.finishRoll(for: extraID)
                        guard await waitFor({ !game.isRolling && game.rollCount == extra + 1 }) else { return }
                    }
                }
                let seat = game.localSeat!
                guard game.commitScore(for: category) else { log("FAILED_SCORE"); return }
                guard await waitFor({ game.scoreSheet(forSeat: seat).contains(category) }) else { log("FAILED_COMMIT"); return }
            }
        }
        guard await waitFor({ game.completedResult != nil }) else { log("FAILED_RESULT"); return }
        log("PASSED standings=\(game.completedResult!.standings.count)")
        if ProcessInfo.processInfo.arguments.contains("--restart-from-results") {
            guard await waitFor({ game.completedResult == nil && game.canStartRoll && game.rollCount == 0 }) else {
                log("FAILED_RESULT_RESTART"); return
            }
            guard game.scoreSheets.values.allSatisfy({ $0.entries.isEmpty }) else { log("FAILED_RESET_SCORES"); return }
            log("RESTART_PASSED")
        }
    }
}
#endif
