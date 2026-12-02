import SwiftUI
import Foundation

struct GameResultView: View {
    @Environment(YachtGame.self) private var game
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 20) {
            if let result = game.completedResult {
                summary(result)
                if result.isMultiplayer {
                    VStack(spacing: 8) {
                        HStack {
                            Text(L10n.tr("result.rankings")).font(.headline)
                            Spacer()
                            Text(L10n.people(result.standings.count)).foregroundStyle(.secondary)
                        }
                        ForEach(result.standings) { standing in
                            standingRow(standing, localSeat: result.localSeat)
                        }
                    }
                }
                HStack(spacing: 12) {
                    Button {
                        openWindow(id: GameWindow.tableID, value: GameWindow.tableValue)
                        dismissWindow(id: GameWindow.resultID)
                    } label: {
                        Text(L10n.tr("result.scoreboard"))
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(YachtTileButtonStyle(fill: Color.primary.opacity(0.1), border: Color.primary.opacity(0.12)))
                    .accessibilityIdentifier("result.showScoreboard")

                    Button(action: restartGame) {
                        Label(L10n.tr("common.newGame"), systemImage: "arrow.counterclockwise")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(YachtTileButtonStyle(fill: Color.accentColor, border: Color.accentColor))
                    .foregroundStyle(.white)
                    .disabled(!game.canStartNewGame)
                    .accessibilityIdentifier("result.newGame")
                }
            } else {
                Text(L10n.tr("result.empty")).font(.title2)
                Button(L10n.tr("common.close")) { dismissWindow(id: GameWindow.resultID) }
            }
        }
        .padding(28)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: game.completedResult?.id) { _, newValue in
            if newValue == nil { dismissWindow(id: GameWindow.resultID) }
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--restart-from-results") {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                FileHandle.standardOutput.write(Data("RESULT_RESTART_REQUEST enabled=\(game.canStartNewGame)\n".utf8))
                restartGame()
            }
            #endif
        }
        .onAppear {
            #if DEBUG
            FileHandle.standardOutput.write(Data("RESULT_WINDOW_OPENED standings=\(game.completedResult?.standings.count ?? 0)\n".utf8))
            #endif
        }
    }

    private func restartGame() {
        guard game.startNewGame() else { return }
        // Resume/reopen the tabletop immediately so its renderer can process the
        // queued shared reset; do not wait in a disabled results window.
        openWindow(id: GameWindow.tableID, value: GameWindow.tableValue)
        dismissWindow(id: GameWindow.resultID)
    }

    private func summary(_ result: YachtGameResult) -> some View {
        VStack(spacing: 12) {
            Image(systemName: result.outcome == .win || result.outcome == .tiedWin ? "trophy.fill" : "flag.checkered")
                .font(.system(size: 42))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(result.title)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            if let standing = result.localStanding ?? (result.isMultiplayer ? nil : result.standings.first) {
                if result.isMultiplayer {
                    Text(L10n.tr("result.myRank", standing.rankLabel, result.standings.count))
                        .font(.title2.weight(.semibold))
                }
                Text(L10n.tr("result.score")).font(.subheadline).foregroundStyle(.secondary)
                Text(L10n.tr("result.points", standing.score))
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
            } else {
                Text(L10n.tr("result.allPlayers"))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func standingRow(_ standing: YachtGameResult.Standing, localSeat: Int?) -> some View {
        HStack(spacing: 12) {
            Text(standing.rankLabel)
                .font(.headline)
                .frame(width: 84, alignment: .leading)
            Text(standing.seat == localSeat ? L10n.tr("player.you") : standing.name)
                .fontWeight(standing.seat == localSeat ? .bold : .regular)
            Spacer()
            Text(L10n.tr("result.points", standing.score)).font(.headline).monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(standing.seat == localSeat ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
