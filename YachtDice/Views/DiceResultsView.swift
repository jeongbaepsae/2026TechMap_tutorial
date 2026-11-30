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
        VStack(spacing: 10) {
            if let turnTitle { Text(turnTitle).font(.headline) }
            header
            diceRow
            footer
        }

    }

    private var header: some View {
        HStack {
            Text("주사위")
                .font(.headline)

            Spacer()
            ShareLink(item: YachtDiceActivity(), preview: SharePreview("Yacht Dice")) {
                Image(systemName: "shareplay").accessibilityLabel("SharePlay")
            }
            Text("굴림 \(rollCount) / \(maximumRollCount)")
                .font(.subheadline)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(.secondary)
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
        VStack(spacing: 10) {
            HStack {
                Text("합계")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                Text(totalScoreText)
                    .font(.title3)
                    .fontWeight(.bold)
                    .monospacedDigit()
            }

            if canSelectDice {
                Text("주사위를 탭하면 고정 · 다시 탭하면 해제")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if shouldShowScoreGuide {
                Label(
                    "점수판에서 기록할 항목을 선택하세요",
                    systemImage: "list.bullet.clipboard"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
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

    private var shouldShowScoreGuide: Bool {
        rollCount >= maximumRollCount && !isGameFinished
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
            return "Die \(index + 1), not rolled"
        }

        return isHeld
            ? "Die \(index + 1), \(value), held"
            : "Die \(index + 1), \(value)"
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
