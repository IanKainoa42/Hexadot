import SwiftUI

enum AppTheme {
    static let background = Color(red: 0.055, green: 0.058, blue: 0.063)
    static let panel = Color(red: 0.082, green: 0.086, blue: 0.094)
    static let panelRaised = Color(red: 0.112, green: 0.118, blue: 0.128)
    static let board = Color(red: 0.043, green: 0.046, blue: 0.051)
    static let cell = Color(red: 0.105, green: 0.111, blue: 0.121)
    static let void = Color(red: 0.025, green: 0.027, blue: 0.030)
    static let ink = Color(red: 0.92, green: 0.93, blue: 0.95)
    static let muted = Color(red: 0.61, green: 0.63, blue: 0.68)
    static let line = Color.white.opacity(0.09)

    static var backgroundGradient: some View {
        ZStack {
            background
            LinearGradient(
                colors: [Color.white.opacity(0.035), .clear, Color.black.opacity(0.10)],
                startPoint: .top,
                endPoint: .bottom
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
