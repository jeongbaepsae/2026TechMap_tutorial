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
                Button("닫기", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).buttonBorderShape(.circle)
            }

            HStack(spacing: 10) {
                if game.sharePlay.isStarting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: game.sharePlay.phase == .connected ? "person.2.fill" : "shareplay")
                        .foregroundStyle(Color.accentColor)
                }
                Text(game.sharePlay.title).font(.headline)
            }
            .accessibilityIdentifier("sharePlay.status")

            if game.sharePlay.hasSession {
                Text(game.sharePlay.participantCount > 0
                     ? "참여 \(game.sharePlay.participantCount)명 · 나 포함" : "참여 인원 확인 중…")
                    .font(.subheadline).monospacedDigit()
                Text(game.sharePlay.phase == .connected
                     ? "게임판에 플레이어별 점수와 차례가 표시됩니다."
                     : "상대방도 같은 버전의 앱을 열고 SharePlay에 참여해 주세요.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. 두 Vision Pro에 같은 버전의 앱을 설치해 주세요.")
                    Text("2. FaceTime으로 통화하거나, 홈의 사람 → 근처에서 상대방을 초대해 주세요.")
                    Text("3. 상대방이 연결되면 아래 버튼으로 게임을 시작하세요.")
                }
                .font(.subheadline).foregroundStyle(.secondary)

                Label(groupState.isEligibleForGroupSession ? "함께 플레이할 준비가 됐어요" : "FaceTime 또는 근처 공유 연결이 필요해요",
                      systemImage: groupState.isEligibleForGroupSession ? "checkmark.circle" : "info.circle")
                    .font(.caption)
            }

            if game.isHotSeat {
                Text("Hot-seat는 한 기기에서 차례를 시험하는 기능입니다. Off로 바꾼 뒤 SharePlay를 시작해 주세요.")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let issue = game.sharePlay.issue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("sharePlay.issue")
            }

            if game.sharePlay.hasSession {
                Button("SharePlay 나가기") { game.sharePlay.leave() }
                    .frame(maxWidth: .infinity)
            } else {
                Button {
                    Task { await game.sharePlay.start(isEligible: groupState.isEligibleForGroupSession) }
                } label: {
                    Text(game.sharePlay.isStarting ? "연결 중…" : "함께 플레이 시작")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(YachtTileButtonStyle(fill: .accentColor, border: .accentColor))
                .foregroundStyle(.white)
                .disabled(!groupState.isEligibleForGroupSession || game.sharePlay.isStarting || game.isHotSeat || game.isRolling)
                .accessibilityIdentifier("sharePlay.start")
                if game.isRolling {
                    Text("주사위가 멈춘 뒤 시작할 수 있어요.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(24)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
    }
}
