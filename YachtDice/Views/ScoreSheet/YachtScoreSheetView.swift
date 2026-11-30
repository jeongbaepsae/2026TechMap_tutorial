import SwiftUI

struct ScoreSheetPlayer: Identifiable {
    let seat: Int
    let name: String
    let totalScore: Int
    let isTurn: Bool
    let isShown: Bool

    var id: Int { seat }
}

struct YachtScoreSheetView: View {
    let scoreSheet: YachtScoreSheet
    let previews: [YachtCategory: Int]
    let canCommitScore: Bool
    var title = "Yacht Score Sheet"
    // Shown as a tappable bar when more than one player is seated.
    var players: [ScoreSheetPlayer] = []
    var isGameFinished: Bool
    var finishMessage: String
    var onSelectPlayer: (Int) -> Void = { _ in }
    let onSelectCategory: (YachtCategory) -> Void
    let onStartNewGame: () -> Void

    @State private var showingRestartConfirmation = false

    private var upperCategories: [YachtCategory] {
        YachtCategory.allCases.filter { $0.section == .upper }
    }

    private var lowerCategories: [YachtCategory] {
        YachtCategory.allCases.filter { $0.section == .lower }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if players.count > 1 {
                playersBar
            }

            header
            if showingRestartConfirmation {
                VStack(alignment: .leading, spacing: 8) {
                    Text("현재 점수와 주사위를 초기화할까요?").font(.subheadline)
                    HStack {
                        Button("계속하기") { showingRestartConfirmation = false }
                        Button("새 게임 시작", role: .destructive) {
                            showingRestartConfirmation = false
                            onStartNewGame()
                        }
                    }
                }
            }

            HStack(alignment: .top, spacing: 20) {
                numbersSection

                Divider()

                YachtScoreSectionView(
                    title: "Combinations",
                    categories: lowerCategories,
                    scoreSheet: scoreSheet,
                    previews: previews,
                    canCommitScore: canCommitScore,
                    onSelectCategory: onSelectCategory
                )
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }

            Divider()

            totalSection

            if isGameFinished {
                gameFinishedSection
            }
        }
        .padding(20)
        .frame(width: 680)
        .glassBackgroundEffect()
    }

    private var playersBar: some View {
        HStack(spacing: 8) {
            ForEach(players) { player in
                Button {
                    onSelectPlayer(player.seat)
                } label: {
                    HStack(spacing: 6) {
                        if player.isTurn {
                            Image(systemName: "dice.fill")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                        }
                        Text(player.name)
                            .font(.subheadline)
                            .fontWeight(player.isShown ? .bold : .regular)
                        Text("\(player.totalScore)")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        player.isShown ? Color.accentColor.opacity(0.25) : Color.clear,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "\(player.name), \(player.totalScore) points\(player.isTurn ? ", current turn" : "")"
                )
            }
        }
    }

    private var header: some View {
        HStack {
            Text(title)
                .font(.headline)

            Spacer()

            Text("\(scoreSheet.entries.count) / \(YachtCategory.allCases.count)")
                .font(.subheadline)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Button {
                if scoreSheet.isComplete {
                    onStartNewGame()
                } else {
                    showingRestartConfirmation = true
                }
            } label: {
                Label("New Game", systemImage: "arrow.counterclockwise")
            }
        }
    }

    private var numbersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            YachtScoreSectionView(
                title: "Numbers",
                categories: upperCategories,
                scoreSheet: scoreSheet,
                previews: previews,
                canCommitScore: canCommitScore,
                onSelectCategory: onSelectCategory
            )

            NumbersBonusView(scoreSheet: scoreSheet)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var totalSection: some View {
        VStack(spacing: 8) {
            if scoreSheet.numbersBonusScore > 0 {
                HStack {
                    Label(
                        "Numbers Bonus",
                        systemImage: "sparkles"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    Text("+\(scoreSheet.numbersBonusScore)")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.accentColor)
                        .monospacedDigit()
                }
            }

            HStack {
                Text("Total Score")
                    .font(.headline)

                Spacer()

                Text("\(scoreSheet.totalScore)")
                    .font(.title2)
                    .fontWeight(.bold)
                    .monospacedDigit()
            }
        }
    }

    private var gameFinishedSection: some View {
        VStack(spacing: 12) {
            Label(
                "Game Complete",
                systemImage: "flag.checkered"
            )
            .font(.headline)

            Text(finishMessage)
                .font(.title3)
                .fontWeight(.bold)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}
