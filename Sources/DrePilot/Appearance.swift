import SwiftUI

extension Color {
    static let ink = Color.primary
    static let dim = Color(nsColor: .secondaryLabelColor)
    static let line = Color(nsColor: .separatorColor)
    static let panel = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? NSColor(white: 0.164, alpha: 1) : .controlBackgroundColor
    })

    // Retain DrePilot's warm accent, with different contrast against each
    // system appearance. Resolve at draw time, including in a live popover.
    static let copper = Color(nsColor: NSColor(name: nil) { appearance in
        switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
        case .darkAqua: return NSColor(srgbRed: 1, green: 0.62, blue: 0.35, alpha: 1)
        case .accessibilityHighContrastDarkAqua: return NSColor(srgbRed: 1, green: 0.75, blue: 0.49, alpha: 1)
        case .accessibilityHighContrastAqua: return NSColor(srgbRed: 0.52, green: 0.16, blue: 0.03, alpha: 1)
        default: return NSColor(srgbRed: 0.72, green: 0.265, blue: 0.08, alpha: 1)
        }
    })
}

extension View {
    // Keep text and charts on stable surfaces. Only action controls float
    // above them, so the system can handle translucency and interaction.
    func contentPanel(radius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color.panel, in: shape)
            .overlay(shape.strokeBorder(Color.line.opacity(0.6), lineWidth: 0.75).allowsHitTesting(false))
    }

    @ViewBuilder func primaryAction() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent).controlSize(.large)
        } else {
            buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    @ViewBuilder func secondaryAction() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}

struct TemperatureButtons<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 8) { content() }
        } else {
            content()
        }
    }
}
