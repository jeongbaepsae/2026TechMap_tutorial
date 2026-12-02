import SwiftUI

struct NumbersBonusView: View {
    let scoreSheet: YachtScoreSheet

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("score.bonus"))
                        .font(.caption)
                        .fontWeight(.semibold)

                    Text("\(scoreSheet.numbersScore) / \(YachtBonusRule.targetScore)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Spacer()

                bonusStatus
            }

            ProgressView(
                value: Double(
                    min(
                        scoreSheet.numbersScore,
                        YachtBonusRule.targetScore
                    )
                ),
                total: Double(YachtBonusRule.targetScore)
            )
        }
        .padding(10)
        .background(
            .regularMaterial,
            in: RoundedRectangle(cornerRadius: 10)
        )
    }

    @ViewBuilder
    private var bonusStatus: some View {
        if scoreSheet.hasNumbersBonus {
            Label(
                "+\(YachtBonusRule.bonusScore)",
                systemImage: "checkmark.circle.fill"
            )
            .font(.caption)
            .fontWeight(.bold)
            .foregroundStyle(Color.accentColor)

        } else if scoreSheet.isNumbersSectionComplete {
            Text(L10n.tr("score.bonusMissed"))
                .font(.caption)
                .foregroundStyle(.secondary)

        } else {
            VStack(alignment: .trailing, spacing: 2) {
                Text(L10n.tr("score.bonusRemaining", scoreSheet.remainingNumbersScoreForBonus))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .monospacedDigit()

                Text(L10n.tr("score.bonusReward", YachtBonusRule.bonusScore))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
