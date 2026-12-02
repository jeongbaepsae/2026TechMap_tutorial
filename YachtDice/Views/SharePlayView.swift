import SwiftUI
import GroupActivities

struct SharePlayView: View {
    @Environment(YachtGame.self) private var game
    @Environment(\.dismiss) private var dismiss
    @StateObject private var groupState = GroupStateObserver()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image("SharePlayIcon")
                    .resizable().scaledToFit().frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text("SharePlay").font(.title3.bold())
                Spacer()
                Button(L10n.tr("common.close"), systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).buttonBorderShape(.circle)
            }

            HStack(spacing: 10) {
                if game.sharePlay.isStarting || game.sharePlay.isSynchronizing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: game.sharePlay.isGameReady ? "person.2.fill" : "shareplay")
                        .foregroundStyle(Color.accentColor)
                }
                Text(game.sharePlay.title).font(.headline)
            }
            .accessibilityIdentifier("sharePlay.status")

            if game.sharePlay.hasSession {
                Text(game.sharePlay.participantCount > 0
                     ? L10n.tr("share.participants", L10n.people(game.sharePlay.participantCount)) : L10n.tr("share.counting"))
                    .font(.subheadline).monospacedDigit()
                Text(L10n.tr("share.seated", game.sharePlay.seatedPlayerCount, game.sharePlay.participantCount))
                    .font(.caption).foregroundStyle(.secondary)
                Text(game.sharePlay.isGameReady
                     ? L10n.tr("share.connectedHelp")
                     : L10n.tr(game.sharePlay.isSynchronizing ? "share.synchronizingHelp" : "share.waitingHelp"))
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.tr("share.step1"))
                    Text(L10n.tr("share.step2"))
                    Text(L10n.tr("share.step3"))
                }
                .font(.subheadline).foregroundStyle(.secondary)

                Label(groupState.isEligibleForGroupSession ? L10n.tr("share.eligible") : L10n.tr("share.ineligible"),
                      systemImage: groupState.isEligibleForGroupSession ? "checkmark.circle" : "info.circle")
                    .font(.caption)
            }

            if game.isHotSeat {
                Text(L10n.tr("share.hotSeatHelp"))
                    .font(.caption).foregroundStyle(.orange)
            }
            if let issue = game.sharePlay.issue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("sharePlay.issue")
            }

            if game.sharePlay.hasSession {
                Button(L10n.tr("share.leave")) { game.sharePlay.leave() }
                    .frame(maxWidth: .infinity)
            } else {
                Button {
                    Task { await game.sharePlay.start(isEligible: groupState.isEligibleForGroupSession) }
                } label: {
                    Text(game.sharePlay.isStarting ? L10n.tr("share.starting") : L10n.tr("share.start"))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(YachtTileButtonStyle(fill: .accentColor, border: .accentColor))
                .foregroundStyle(.white)
                .disabled(!groupState.isEligibleForGroupSession || game.sharePlay.isStarting || game.isHotSeat || game.isRolling)
                .accessibilityIdentifier("sharePlay.start")
                if game.isRolling {
                    Text(L10n.tr("share.waitForDice"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(24)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
    }
}
