import SwiftUI

extension Color {
    /// Burnt orange from the prototype (#C2410C).
    static let accent = Color(red: 0xC2 / 255, green: 0x41 / 255, blue: 0x0C / 255)
    /// Light orange tint (#FFF1E8) for badges and highlights.
    static let accentTint = Color(red: 0xFF / 255, green: 0xF1 / 255, blue: 0xE8 / 255)
    /// Darker orange (#9A3412) for text on the tint.
    static let accentDeep = Color(red: 0x9A / 255, green: 0x34 / 255, blue: 0x12 / 255)
}

/// Small rounded label, e.g. "Separable verb" or "B1".
struct Badge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.accentDeep)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.accentTint, in: Capsule())
    }
}

/// White rounded card used across screens.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(.separator).opacity(0.5)))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}
