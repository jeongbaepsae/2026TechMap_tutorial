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
    var title = L10n.tr("score.title")
    // Shown as a tappable bar when more than one player is seated.
    var players: [ScoreSheetPlayer] = []
    var isGameFinished: Bool
    var onShowResult: () -> Void = {}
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
                    Text(L10n.tr("score.restartQuestion")).font(.subheadline)
                    HStack {
                        Button(L10n.tr("common.continue")) { showingRestartConfirmation = false }
                        Button(L10n.tr("common.newGame"), role: .destructive) {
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
                    title: L10n.tr("score.combinations"),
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
                    L10n.tr(player.isTurn ? "score.playerTurnA11y" : "score.playerA11y", player.name, player.totalScore)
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

            if isGameFinished {
                Button(L10n.tr("score.results"), systemImage: "trophy") { onShowResult() }
            }
            Button {
                if isGameFinished {
                    onStartNewGame()
                } else {
                    showingRestartConfirmation = true
                }
            } label: {
                Label(L10n.tr("common.newGame"), systemImage: "arrow.counterclockwise")
            }
        }
    }

    private var numbersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            YachtScoreSectionView(
                title: L10n.tr("score.numbers"),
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
                        L10n.tr("score.bonus"),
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
                Text(L10n.tr("score.total"))
                    .font(.headline)

                Spacer()

                Text("\(scoreSheet.totalScore)")
                    .font(.title2)
                    .fontWeight(.bold)
                    .monospacedDigit()
            }
        }
    }

}
