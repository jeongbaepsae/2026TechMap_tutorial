import SwiftUI
import Foundation

struct GameSettingsView: View {
    @Environment(YachtGame.self) private var game
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("설정").font(.title3.bold())
                Spacer()
                Button("닫기", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
            }
            Text("손으로 통을 움켜쥐고 흔들려면 손 사용을 켜 주세요.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button { Task { await toggleHandMode() } } label: {
                Label(game.immersiveActive ? "손 사용 끄기" : "손으로 잡기", systemImage: "hand.raised.fill")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(YachtTileButtonStyle(fill: .accentColor, border: .accentColor))
            .foregroundStyle(.white)
            .disabled(game.immersiveTransitioning || game.isRolling)
            .accessibilityIdentifier("settings.handMode")

            if game.immersiveTransitioning {
                ProgressView("손 사용을 변경하는 중…")
            } else if game.isRolling {
                Text("주사위가 멈춘 뒤 바꿀 수 있어요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let issue = game.handInputIssue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            #if DEBUG
            FileHandle.standardOutput.write(Data("GAME_SETTINGS_OPENED\n".utf8))
            #endif
        }
    }

    @MainActor
    private func toggleHandMode() async {
        guard !game.immersiveTransitioning, !game.isRolling else { return }
        game.immersiveTransitioning = true
        defer { game.immersiveTransitioning = false }
        game.handInputIssue = nil
        game.cancelForSceneChange()
        if game.immersiveActive {
            await dismissImmersiveSpace()
            game.immersiveActive = false
            dismiss()
        } else {
            switch await openImmersiveSpace(id: "HandTable") {
            case .opened:
                game.immersiveActive = true
                // Keep settings open when the provider reports an immediate error.
                if game.handInputIssue == nil { dismiss() }
            case .userCancelled: break
            case .error:
                game.handInputIssue = "손 사용을 켜지 못했어요. 다시 시도해 주세요."
            @unknown default:
                game.handInputIssue = "손 사용을 켜지 못했어요. 다시 시도해 주세요."
            }
        }
    }
}
