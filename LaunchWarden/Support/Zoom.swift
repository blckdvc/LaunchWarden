import SwiftUI

/// Zoom global de l'interface (⌘+ / ⌘− / ⌘0), mémorisé entre les lancements.
enum UIZoom {
    static let key = "uiZoom"
    static let steps: [Double] = [0.8, 0.9, 1.0, 1.1, 1.25, 1.4, 1.6, 1.8, 2.0]
    static let baseSize: CGFloat = 13

    static func next(after value: Double) -> Double { steps.first { $0 > value + 0.001 } ?? steps.last! }
    static func previous(before value: Double) -> Double { steps.last { $0 < value - 0.001 } ?? steps.first! }
}

private struct UIZoomKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    var uiZoom: CGFloat {
        get { self[UIZoomKey.self] }
        set { self[UIZoomKey.self] = newValue }
    }
}

enum ScaledStyle {
    case body, callout, caption, headline, title3, title

    var size: CGFloat {
        switch self {
        case .body: 13
        case .callout: 12
        case .caption: 10
        case .headline: 13
        case .title3: 15
        case .title: 22
        }
    }

    var weight: Font.Weight { self == .headline ? .semibold : .regular }
}

private struct ScaledFont: ViewModifier {
    @Environment(\.uiZoom) private var zoom
    let style: ScaledStyle
    let design: Font.Design

    func body(content: Content) -> some View {
        content.font(.system(size: style.size * zoom, weight: style.weight, design: design))
    }
}

extension View {
    func scaledFont(_ style: ScaledStyle, design: Font.Design = .default) -> some View {
        modifier(ScaledFont(style: style, design: design))
    }

    /// Applique le zoom à toute une hiérarchie de vues.
    func uiZoom(_ zoom: Double) -> some View {
        environment(\.uiZoom, CGFloat(zoom))
            .environment(\.font, .system(size: UIZoom.baseSize * CGFloat(zoom)))
    }
}

/// Commandes du menu Présentation.
struct ZoomCommands: Commands {
    @AppStorage(UIZoom.key) private var zoom = 1.0

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Divider()
            Button("Zoom In") { zoom = UIZoom.next(after: zoom) }
                .keyboardShortcut("+")
                .disabled(zoom >= UIZoom.steps.last!)
            Button("Zoom Out") { zoom = UIZoom.previous(before: zoom) }
                .keyboardShortcut("-")
                .disabled(zoom <= UIZoom.steps.first!)
            Button("Actual Size") { zoom = 1.0 }
                .keyboardShortcut("0")
                .disabled(zoom == 1.0)
        }
    }
}

/// Raccourci ⌘= en plus de ⌘+ (selon le clavier, « + » demande Maj).
struct ZoomShortcutCatcher: View {
    @AppStorage(UIZoom.key) private var zoom = 1.0

    var body: some View {
        Button("") { zoom = UIZoom.next(after: zoom) }
            .keyboardShortcut("=")
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }
}
