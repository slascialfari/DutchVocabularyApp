import SwiftUI

extension Color {
    /// Burnt orange from the prototype (#C2410C).
    static let accent = Color(red: 0xC2 / 255, green: 0x41 / 255, blue: 0x0C / 255)
    /// Light orange tint (#FFF1E8) for badges and highlights; a dark warm brown (#3A2418) in dark mode.
    static let accentTint = adaptive(light: 0xFFF1E8, dark: 0x3A2418)
    /// Darker orange (#9A3412) for text on the tint; a light orange (#FDBA8C) in dark mode.
    static let accentDeep = adaptive(light: 0x9A3412, dark: 0xFDBA8C)

    private static func adaptive(light: Int, dark: Int) -> Color {
        func color(_ hex: Int) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? color(dark) : color(light) })
    }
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
