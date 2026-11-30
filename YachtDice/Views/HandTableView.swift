import SwiftUI
import RealityKit

/// The immersive space provides hand tracking only. The volume retains the one
/// TabletopKit renderer, its entities, ornaments, and window placement throughout.
struct HandTableView: View {
    @Environment(YachtGame.self) private var game
    @State private var hands = HandCupController()

    var body: some View {
        RealityView { content in
            // A live RealityView is required for .immersiveSpace coordinate conversion.
            let reference = Entity()
            reference.name = "Hand tracking coordinate reference"
            content.add(reference)
        }
        // Window focus can make this scene inactive while it remains open.
        // Keep the session alive for the view lifetime; ARKit owns pause/resume.
        .task { await hands.run(game: game) }
        .onDisappear {
            hands.stop(game: game)
            game.cancelForSceneChange()
            game.handInputDetails = ""
            game.immersiveActive = false
            game.handTrackingMessage = "손 모드를 열면 통을 직접 움켜쥘 수 있어요."
        }
    }
}
