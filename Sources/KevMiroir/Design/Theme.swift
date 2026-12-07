import SwiftUI

/// Direction artistique KevMiroir : nuit profonde, verre dépoli, accent « néon corail → violet ».
enum Theme {
    static let background = Color(red: 0.035, green: 0.039, blue: 0.067)
    static let surface = Color(red: 0.075, green: 0.082, blue: 0.125)
    static let surfaceHigh = Color(red: 0.11, green: 0.12, blue: 0.18)
    static let stroke = Color.white.opacity(0.08)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.38)

    static let coral = Color(red: 1.0, green: 0.42, blue: 0.38)
    static let violet = Color(red: 0.55, green: 0.36, blue: 1.0)
    static let cyan = Color(red: 0.25, green: 0.85, blue: 0.95)
    static let success = Color(red: 0.30, green: 0.88, blue: 0.56)
    static let warning = Color(red: 1.0, green: 0.76, blue: 0.30)

    static let accent = LinearGradient(colors: [coral, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let backdrop = RadialGradient(colors: [violet.opacity(0.22), background.opacity(0)], center: .topTrailing,
                                         startRadius: 40, endRadius: 700)
    static let backdrop2 = RadialGradient(colors: [coral.opacity(0.14), background.opacity(0)], center: .bottomLeading,
                                          startRadius: 20, endRadius: 600)

    static func title(_ size: CGFloat = 28) -> Font { .system(size: size, weight: .bold, design: .rounded) }
    static func body(_ size: CGFloat = 13, weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .rounded) }
    static func mono(_ size: CGFloat = 11) -> Font { .system(size: size, weight: .semibold, design: .monospaced) }
}

/// Carte translucide réutilisée partout.
struct Card<Content: View>: View {
    var highlighted = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(highlighted ? Theme.surfaceHigh : Theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(highlighted ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.stroke), lineWidth: highlighted ? 1.5 : 1)
            )
            .shadow(color: highlighted ? Theme.violet.opacity(0.25) : .clear, radius: 18, y: 6)
    }
}

/// Bouton principal dégradé.
struct GlowButtonStyle: ButtonStyle {
    var enabled = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.body(15, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 26)
            .padding(.vertical, 13)
            .background(Capsule().fill(enabled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.08))))
            .shadow(color: enabled ? Theme.coral.opacity(configuration.isPressed ? 0.2 : 0.45) : .clear, radius: 16, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Petit bouton icône de la barre de jeu.
struct ChipButtonStyle: ButtonStyle {
    var active = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.body(12, weight: .semibold))
            .foregroundStyle(active ? .white : Theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(configuration.isPressed ? 0.16 : 0.07)))
            )
    }
}

/// Logo : un téléphone qui « se reflète » en écran.
struct LogoMark: View {
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Theme.accent)
            RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
                .strokeBorder(.white, lineWidth: size * 0.06)
                .frame(width: size * 0.32, height: size * 0.52)
                .offset(x: -size * 0.12)
            RoundedRectangle(cornerRadius: size * 0.06, style: .continuous)
                .fill(.white.opacity(0.85))
                .frame(width: size * 0.30, height: size * 0.20)
                .offset(x: size * 0.17, y: size * 0.02)
            Image(systemName: "arrow.right")
                .font(.system(size: size * 0.16, weight: .black))
                .foregroundStyle(.white)
                .offset(x: size * 0.02, y: -size * 0.2)
        }
        .frame(width: size, height: size)
    }
}
