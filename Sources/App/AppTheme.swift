import SwiftUI

enum AppTheme {
    static let background = Color(red: 0.031, green: 0.047, blue: 0.094)
    static let panel = Color(red: 0.055, green: 0.078, blue: 0.149)
    static let panelRaised = Color(red: 0.075, green: 0.106, blue: 0.188)
    static let ink = Color(red: 0.91, green: 0.93, blue: 0.98)
    static let muted = Color(red: 0.56, green: 0.60, blue: 0.72)
    static let line = Color.white.opacity(0.08)

    static var backgroundGradient: some View {
        ZStack {
            background
            RadialGradient(
                colors: [Color(red: 0.07, green: 0.13, blue: 0.25), .clear],
                center: UnitPoint(x: 0.18, y: 0),
                startRadius: 0,
                endRadius: 620
            )
            RadialGradient(
                colors: [Color(red: 0.10, green: 0.06, blue: 0.20), .clear],
                center: UnitPoint(x: 1, y: 0.08),
                startRadius: 0,
                endRadius: 520
            )
        }
    }
}
struct PanelStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(AppTheme.line)
            }
    }
}

extension View {
    func panelStyle() -> some View { modifier(PanelStyle()) }
}
