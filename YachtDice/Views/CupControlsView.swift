import SwiftUI

/// Embedded in the result panel; technical tracking diagnostics stay out of play.
struct CupControlsView: View {
    @Environment(YachtGame.self) private var game
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    Task { @MainActor in
                        guard !game.immersiveTransitioning else { return }
                        game.immersiveTransitioning = true
                        game.handInputIssue = nil
                        game.cancelForSceneChange()
                        if game.immersiveActive {
                            await dismissImmersiveSpace()
                            game.immersiveActive = false
                        } else {
                            switch await openImmersiveSpace(id: "HandTable") {
                            case .opened: game.immersiveActive = true
                            case .userCancelled: break
                            case .error: game.handInputIssue = "손 사용을 켜지 못했어요. 다시 시도해 주세요."
                            @unknown default: game.handInputIssue = "손 사용을 켜지 못했어요. 다시 시도해 주세요."
                            }
                        }
                        game.immersiveTransitioning = false
                    }
                } label: {
                    Label(game.immersiveActive ? "손 사용 끄기" : "손으로 잡기", systemImage: "hand.raised.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: 12))
                .disabled(game.immersiveTransitioning || game.isRolling)
            }
            if game.cupPhase == .shaking || game.cupPhase == .ready {
                HStack(spacing: 8) {
                    ForEach(0..<CupMotionTracker.requiredShakes, id: \.self) { index in
                        Capsule()
                            .fill(index < game.cupShakeCount ? Color.blue : Color.secondary.opacity(0.25))
                            .frame(height: 5)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("흔들기 \(game.cupShakeCount) / \(CupMotionTracker.requiredShakes)")
            }
            Text(game.cupInstruction)
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let issue = game.handInputIssue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
