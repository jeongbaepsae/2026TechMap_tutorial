import SwiftUI

/// One rendered surface owns the background, border, hit shape, and hover effect.
/// Applying hover to the outer Button while shaping only its label can use
/// different bounds, especially when the background is outside the button.
struct YachtTileButtonStyle: ButtonStyle {
    var fill: Color
    var border: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        configuration.label
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(border, lineWidth: 1) }
            .contentShape([.interaction, .hoverEffect], shape)
            .hoverEffect(.highlight, isEnabled: isEnabled)
            .clipShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}
