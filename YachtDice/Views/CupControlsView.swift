import SwiftUI

/// Compact instruction row; hand controls and errors live in the settings popover.
struct CupControlsView: View {
    @Environment(YachtGame.self) private var game
    @State private var showingSettings = false
    @State private var showingSharePlay = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Text(game.cupInstruction)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button { showingSharePlay.toggle() } label: {
                        Image(systemName: "shareplay")
                            .font(.title3)
                            .foregroundStyle(game.sharePlay.issue != nil ? Color.orange :
                                             game.sharePlay.isGameReady ? Color.accentColor : Color.primary)
                            .frame(width: 44, height: 44)
                            .overlay(alignment: .topTrailing) {
                                if game.sharePlay.issue != nil {
                                    Circle().fill(.orange).frame(width: 7, height: 7).padding(5)
                                }
                            }
                    }
                    .buttonStyle(YachtTileButtonStyle(fill: Color.primary.opacity(0.08), border: .clear))
                    .accessibilityLabel("SharePlay")
                    .accessibilityValue(game.sharePlay.title)
                    .accessibilityIdentifier("game.sharePlay")
                    .popover(isPresented: $showingSharePlay, arrowEdge: .bottom) {
                        SharePlayView().environment(game)
                    }

                    Button { showingSettings.toggle() } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.title3)
                            .foregroundStyle(game.handInputIssue == nil ? Color.primary : Color.orange)
                            .frame(width: 44, height: 44)
                            .overlay(alignment: .topTrailing) {
                                if game.handInputIssue != nil {
                                    Circle().fill(.orange).frame(width: 7, height: 7).padding(5)
                                }
                            }
                    }
                    .buttonStyle(YachtTileButtonStyle(fill: Color.primary.opacity(0.08), border: .clear))
                    .accessibilityLabel(L10n.tr("settings.title"))
                    .accessibilityHint(game.handInputIssue == nil ? L10n.tr("settings.handHint") : L10n.tr("settings.issueHint"))
                    .accessibilityIdentifier("game.settings")
                    .popover(isPresented: $showingSettings) {
                        GameSettingsView().environment(game)
                    }
                }
            }
            HStack(spacing: 8) {
                ForEach(0..<CupMotionTracker.requiredShakes, id: \.self) { index in
                    Capsule()
                        .fill(index < game.cupShakeCount ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.tr("cup.progress", game.cupShakeCount, CupMotionTracker.requiredShakes))
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--shareplay-status-smoke") {
                try? await Task.sleep(for: .seconds(2))
                showingSharePlay = true
            }
            if ProcessInfo.processInfo.arguments.contains("--settings-smoke") {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                showingSettings = true
            }
            #endif
        }
    }
}
