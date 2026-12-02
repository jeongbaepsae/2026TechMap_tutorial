import SwiftUI
import Foundation

@MainActor
@main
struct YachtDiceApp: App {
    @State private var game = YachtGame()

    var body: some Scene {
        // visionOS ignores placement requests for the first window. Open the
        // game as a subsequent window so its whole volume uses utility placement.
        WindowGroup(id: GameWindow.launchID) {
            GameLaunchView()
                .environment(\.locale, AppLocalization.shared.locale)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 0.3, height: 0.15, depth: 0.1, in: .meters)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)

        WindowGroup(id: GameWindow.tableID, for: String.self) { _ in
            ContentView().environment(game)
                .environment(\.locale, AppLocalization.shared.locale)
        } defaultValue: { GameWindow.tableValue }
        .windowStyle(.volumetric)
        .defaultSize(width: 0.7, height: 0.6, depth: 0.6, in: .meters)
        .defaultWindowPlacement { _, context in
            #if DEBUG
            FileHandle.standardOutput.write(Data("GAME_WINDOW_PLACEMENT utilityPanel existing=\(context.windows.count)\n".utf8))
            #endif
            return WindowPlacement(.utilityPanel)
        }
        .persistentSystemOverlays(.visible)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        WindowGroup(L10n.tr("result.window"), id: GameWindow.resultID, for: String.self) { _ in
            GameResultView().environment(game)
                .environment(\.locale, AppLocalization.shared.locale)
        } defaultValue: { GameWindow.resultValue }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        ImmersiveSpace(id: "HandTable") {
            HandTableView().environment(game)
                .environment(\.locale, AppLocalization.shared.locale)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }
}
