import SwiftUI
import Foundation

struct GameSettingsView: View {
    @Environment(YachtGame.self) private var game
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.dismiss) private var dismiss
    @Bindable private var localization = AppLocalization.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L10n.tr("settings.title")).font(.title3.bold())
                Spacer()
                Button(L10n.tr("common.close"), systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
            }
            HStack {
                Text(L10n.tr("language.title")).font(.headline)
                Spacer(minLength: 8)
                Picker(L10n.tr("language.title"), selection: $localization.selection) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.title).tag(language)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("settings.language")
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(L10n.tr("settings.cupSide")).font(.headline)
                    Spacer(minLength: 8)
                    Picker(L10n.tr("settings.cupSide"), selection: Binding(get: { game.cupSide }, set: { game.setCupSide($0) })) {
                        ForEach(CupSide.allCases, id: \.self) { side in
                            Text(side.title).tag(side)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 168)
                    .disabled(!game.canChangeCupSide)
                    .accessibilityIdentifier("settings.cupSide")
                }
                if game.sharePlay.hasSession {
                    Text(L10n.tr("settings.cupSharedHelp"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            Text(L10n.tr("settings.handHelp"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button { Task { await toggleHandMode() } } label: {
                Label(game.immersiveActive ? L10n.tr("settings.handOff") : L10n.tr("settings.handOn"), systemImage: "hand.raised.fill")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(YachtTileButtonStyle(fill: .accentColor, border: .accentColor))
            .foregroundStyle(.white)
            .disabled(game.immersiveTransitioning || game.isRolling)
            .accessibilityIdentifier("settings.handMode")

            if game.immersiveTransitioning {
                ProgressView(L10n.tr("settings.handChanging"))
            } else if game.isRolling {
                Text(L10n.tr("settings.wait"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let issue = game.handInputIssue {
                Label(L10n.tr(issue), systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            #if DEBUG
            guard ProcessInfo.processInfo.arguments.contains("--language-switch-smoke") else { return }
            let previous = localization.selection
            let generation = game.sharedGeneration
            let rolls = game.rollCount
            defer { localization.selection = previous }
            for language in [AppLanguage.ko, .en] {
                localization.selection = language
                FileHandle.standardOutput.write(Data("LANGUAGE_SMOKE_\(language.rawValue.uppercased()) title=\(L10n.tr("settings.title"))\n".utf8))
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
            }
            let preserved = game.sharedGeneration == generation && game.rollCount == rolls
            FileHandle.standardOutput.write(Data("LANGUAGE_SMOKE_FINISHED preserved=\(preserved)\n".utf8))
            #endif
        }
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
                game.handInputIssue = "hand.error.open"
            @unknown default:
                game.handInputIssue = "hand.error.open"
            }
        }
    }
}
