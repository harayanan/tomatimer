import AppKit
import SwiftUI

enum Theme {
    static let focus = NSColor(srgbRed: 1.00, green: 0.36, blue: 0.30, alpha: 1)     // tomato
    static let shortBreak = NSColor(srgbRed: 0.20, green: 0.78, blue: 0.48, alpha: 1) // leaf green
    static let longBreak = NSColor(srgbRed: 0.28, green: 0.60, blue: 1.00, alpha: 1)  // calm blue
    static let attention = NSColor(srgbRed: 1.00, green: 0.66, blue: 0.20, alpha: 1)  // amber

    static func nsColor(for phase: Phase) -> NSColor {
        switch phase {
        case .focus: return focus
        case .shortBreak: return shortBreak
        case .longBreak: return longBreak
        }
    }

    static func color(for phase: Phase) -> Color {
        Color(nsColor: nsColor(for: phase))
    }
}

/// Blur backdrop for SwiftUI content hosted in AppKit windows.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blending
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.blendingMode = blending
    }
}

/// Capsule button. Prominent: flat tint fill. Secondary: neutral fill.
/// `minWidth` keeps the width steady when the title changes (Pause / Resume / Start focus).
struct PillButtonStyle: ButtonStyle {
    var tint: Color
    var prominent: Bool = true
    var large: Bool = false
    var minWidth: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 17 : 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, large ? 28 : 20)
            .frame(minWidth: minWidth)
            .padding(.vertical, large ? 12 : 8)
            .background(
                Capsule().fill(prominent ? tint : Color.primary.opacity(0.09))
            )
            .shadow(color: prominent ? Color.black.opacity(0.12) : Color.clear, radius: 1, x: 0, y: 0.5)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Round icon button used beside the primary pill and in the panel header.
struct CircleIconButtonStyle: ButtonStyle {
    var size: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        CircleIconBody(configuration: configuration, size: size)
    }

    private struct CircleIconBody: View {
        let configuration: ButtonStyleConfiguration
        let size: CGFloat
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: size > 30 ? 13 : 12, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(hovering ? 0.85 : 0.65))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.16 : (hovering ? 0.11 : 0.06))))
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
                .contentShape(Circle())
        }
    }
}
