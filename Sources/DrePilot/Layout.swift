import SwiftUI

/// Window geometry in points. Content is capped independently from the
/// window so full-screen controls stay within a comfortable reading width.
struct DrePilotLayout {
    static let minimum = CGSize(width: 360, height: 380)
    static let initial = CGSize(width: 860, height: 610)
    let window: CGSize
    var margin: CGFloat { min(36, max(14, (window.width - 240) / 22)) }
    var contentWidth: CGFloat { min(1160, window.width - 2 * margin) }
    var stacked: Bool { contentWidth < 672 }
    var short: Bool { window.height < 530 }
    var tight: Bool { window.width < 460 }
    var gap: CGFloat { min(36, max(18, contentWidth * 0.033)) }
    var dialColumn: CGFloat { min(470, max(268, contentWidth * 0.404)) }
    var large: Bool { contentWidth >= 940 && window.height >= 675 }

    func splitHeader(preview: Bool, multiple: Bool) -> Bool {
        contentWidth < 662 + (preview ? 80 : 0) + (multiple ? 135 : 0)
    }

    func dialDiameter(height: CGFloat) -> CGFloat {
        min(340, dialColumn - 44, max(178, height - 166), max(208, dialColumn * 0.725))
    }

    func sheetWidth(_ preferred: CGFloat) -> CGFloat { min(preferred, window.width - 20) }
}

private struct DrePilotLayoutKey: EnvironmentKey {
    static let defaultValue = DrePilotLayout(window: DrePilotLayout.initial)
}

extension EnvironmentValues {
    var drePilotLayout: DrePilotLayout {
        get { self[DrePilotLayoutKey.self] }
        set { self[DrePilotLayoutKey.self] = newValue }
    }
}

/// AnyLayout keeps the same controls alive when the columns become rows.
struct AdaptivePanels<Content: View>: View {
    @Environment(\.drePilotLayout) private var layout
    @ViewBuilder let content: () -> Content

    var body: some View {
        let columns = layout.stacked
            ? AnyLayout(VStackLayout(spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: layout.large ? 22 : 16))
        ScrollView {
            columns { content() }.padding(1).frame(maxWidth: .infinity)
        }.scrollBounceBehavior(.basedOnSize)
    }
}

/// Constrain a sheet on small displays without hiding the action buttons.
struct FormSheet<Content: View>: View {
    let layout: DrePilotLayout
    let width: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        let maxHeight = max(300, min(600, layout.window.height - 40))
        ViewThatFits(in: .vertical) {
            form.fixedSize(horizontal: false, vertical: true)
            ScrollView { form }.frame(height: maxHeight)
        }.frame(width: layout.sheetWidth(width))
            .frame(maxHeight: maxHeight)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.paper)
            .environment(\.colorScheme, .light).tint(.copper)
    }

    private var form: some View {
        content().padding(layout.tight ? 18 : 26).frame(maxWidth: .infinity, alignment: .leading)
    }
}
