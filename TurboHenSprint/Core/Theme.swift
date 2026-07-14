import SwiftUI

/// Central design system for Turbo Hen Sprint: colors, gradients, fonts and
/// reusable view modifiers. Keeps the whole app visually consistent.
enum Theme {

    // MARK: Brand palette
    static let ink = Color(hex: 0x1E2140)
    static let inkSoft = Color(hex: 0x5B5E7E)

    static let purple = Color(hex: 0x6C4CE0)
    static let indigo = Color(hex: 0x4534B8)
    static let cyan = Color(hex: 0x22D3EE)
    static let pink = Color(hex: 0xFF4D9D)
    static let gold = Color(hex: 0xFFB020)
    static let green = Color(hex: 0x27C498)
    static let coral = Color(hex: 0xFF6B57)

    // MARK: Gradients
    static var brand: LinearGradient {
        LinearGradient(colors: [purple, Color(hex: 0x8A5CF6), cyan],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var sunrise: LinearGradient {
        LinearGradient(colors: [gold, coral, pink],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var mint: LinearGradient {
        LinearGradient(colors: [green, cyan],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var candy: LinearGradient {
        LinearGradient(colors: [pink, purple],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Soft app background used behind every screen.
    static var screenBackground: LinearGradient {
        LinearGradient(colors: [Color(hex: 0xF4F1FF), Color(hex: 0xEAF6FF)],
                       startPoint: .top, endPoint: .bottom)
    }

    // MARK: Fonts (rounded, playful but legible)
    static func title(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy, design: .rounded)
    }
    static func headline(_ size: CGFloat = 20) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }
    static func body(_ size: CGFloat = 16) -> Font {
        .system(size: size, weight: .medium, design: .rounded)
    }
}

extension Color {
    init(hex: UInt, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

// MARK: - Reusable card style

struct CardBackground: ViewModifier {
    var corner: CGFloat = 24
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(.white)
                    .shadow(color: Theme.ink.opacity(0.10), radius: 14, x: 0, y: 8)
            )
    }
}

extension View {
    func card(corner: CGFloat = 24) -> some View {
        modifier(CardBackground(corner: corner))
    }

    /// Applies a soft full-screen gradient behind the content.
    func screenBackground() -> some View {
        ZStack {
            Theme.screenBackground.ignoresSafeArea()
            self
        }
    }
}
