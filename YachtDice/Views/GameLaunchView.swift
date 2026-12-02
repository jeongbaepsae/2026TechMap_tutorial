import SwiftUI

// A stable value reuses the same game window if opening is requested again.
enum GameWindow {
    static let launchID = "GameLaunch"
    static let tableID = "GameTable"
    static let tableValue = "main"
    static let resultID = "GameResult"
    static let resultValue = "latest"
}

struct GameLaunchView: View {
    @Environment(\.openWindow) private var openWindow
    @State private var canRetry = false

    var body: some View {
        VStack(spacing: 12) {
            ProgressView("게임판을 여는 중…")
            if canRetry {
                Button("다시 열기") { openTable() }
            }
        }
        .padding(20)
        .glassBackgroundEffect()
        .task {
            openTable()
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            canRetry = true
        }
    }

    private func openTable() {
        openWindow(id: GameWindow.tableID, value: GameWindow.tableValue)
    }
}
