#if DEBUG
import SwiftUI

/// A Debug-only control for testing multiplayer turns on a single device.
/// Picking 2–4 players starts a new game where this device plays every seat in turn.
struct HotSeatTestView: View {
    let playerCount: Int
    let isEnabled: Bool
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label(L10n.tr("debug.hotSeat"), systemImage: "ladybug")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Picker(
                L10n.tr("debug.players"),
                selection: Binding(
                    get: { playerCount },
                    set: { onSelect($0) }
                )
            ) {
                Text(L10n.tr("debug.off")).tag(1)
                ForEach(2...YachtCounters.seatCount, id: \.self) { count in
                    Text(L10n.tr("debug.count", count)).tag(count)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 260)
            .disabled(!isEnabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassBackgroundEffect()
    }
}

#Preview {
    HotSeatTestView(playerCount: 2, isEnabled: true, onSelect: { _ in })
}
#endif
