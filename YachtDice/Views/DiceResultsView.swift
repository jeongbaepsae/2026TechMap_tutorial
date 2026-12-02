import SwiftUI

struct DiceResultsView: View {
    let results: [Int]
    let totalScore: Int?
    let heldIndices: Set<Int>
    let canSelectDice: Bool
    let rollCount: Int
    let maximumRollCount: Int
    let isRolling: Bool
    let isGameFinished: Bool
    var turnTitle: String? = nil
    let onTapDie: (Int) -> Void

    private let diceCount = 5

    var body: some View {
        VStack(spacing: 8) {
            header
            diceRow
            footer
        }

    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(L10n.tr("dice.title"))
                .font(.headline)
                .fixedSize()
            Spacer(minLength: 16)
            Text(L10n.tr("dice.selectHelp"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.trailing)
        }
    }

    private var diceRow: some View {
        HStack(spacing: 14) {
            ForEach(0..<diceCount, id: \.self) { index in
                dieButton(at: index)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let turnTitle {
                Text(turnTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(L10n.tr("dice.rolls", rollCount, maximumRollCount))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()

            Spacer(minLength: 4)

            Text(L10n.tr("dice.total"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
            Text(totalScoreText)
                .font(.title3.bold())
                .monospacedDigit()
                .fixedSize()
        }
    }

    private func dieButton(at index: Int) -> some View {
        let isHeld = heldIndices.contains(index)
        let value = dieValue(at: index)

        return Button {
            onTapDie(index)
        } label: {
            ZStack(alignment: .topTrailing) {
                DieFaceSymbol(
                    value: value,
                    size: 44,
                    isHeld: isHeld
                )

                if isHeld {
                    holdBadge
                }
            }
            .frame(width: 56, height: 56)
        }
        .buttonStyle(YachtTileButtonStyle(
            fill: isHeld ? Color.accentColor.opacity(0.16) : Color.white.opacity(0.08),
            border: isHeld ? Color.accentColor.opacity(0.7) : Color.white.opacity(0.16)
        ))
        .disabled(
            !canSelectDice ||
            value == nil ||
            isRolling ||
            isGameFinished
        )
        .accessibilityLabel(
            accessibilityLabel(
                at: index,
                value: value,
                isHeld: isHeld
            )
        )
    }

    private var holdBadge: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .padding(5)
            .background(Color.accentColor, in: Circle())
            .padding(3)
    }

    private var totalScoreText: String {
        guard !results.isEmpty,
              let totalScore else {
            return "–"
        }

        return String(totalScore)
    }

    private func dieValue(at index: Int) -> Int? {
        guard results.indices.contains(index) else {
            return nil
        }

        let value = results[index]
        return 1...6 ~= value ? value : nil
    }

    private func accessibilityLabel(
        at index: Int,
        value: Int?,
        isHeld: Bool
    ) -> String {
        guard let value else {
            return L10n.tr("dice.unrolled", index + 1)
        }

        return isHeld
            ? L10n.tr("dice.selected", index + 1, value)
            : L10n.tr("dice.value", index + 1, value)
    }
}

#Preview {
    DiceResultsView(
        results: [2, 5, 3, 3, 6],
        totalScore: 19,
        heldIndices: [1, 3],
        canSelectDice: true,
        rollCount: 2,
        maximumRollCount: 3,
        isRolling: false,
        isGameFinished: false,
        onTapDie: { index in
            print("Tapped die \(index)")
        }
    )
    .padding()
}
