import AppKit
import SwiftUI

/// Palette: focus is a violet-to-indigo gradient; breaks use teal and blue from the same
/// cool family; amber is kept for reminders. Each phase has a gradient (head = the bright,
/// leading end; tail = the deep end) and an ink colour for text and small glyphs that
/// adapts to light and dark appearance for contrast.
enum Theme {
    struct Hues {
        let head: NSColor
        let tail: NSColor
        let inkLight: NSColor
        let inkDark: NSColor
    }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    static let focusHues = Hues(head: rgb(0x8B5CF6), tail: rgb(0x4F46E5), inkLight: rgb(0x6D28D9), inkDark: rgb(0xA78BFA))
    static let shortBreakHues = Hues(head: rgb(0x2DD4BF), tail: rgb(0x0891B2), inkLight: rgb(0x0F766E), inkDark: rgb(0x5EEAD4))
    static let longBreakHues = Hues(head: rgb(0x60A5FA), tail: rgb(0x6366F1), inkLight: rgb(0x1D4ED8), inkDark: rgb(0x93C5FD))
    static let attentionHues = Hues(head: rgb(0xFBBF24), tail: rgb(0xF59E0B), inkLight: rgb(0xB45309), inkDark: rgb(0xFBBF24))

    static func hues(for phase: Phase) -> Hues {
        switch phase {
        case .focus: return focusHues
        case .shortBreak: return shortBreakHues
        case .longBreak: return longBreakHues
        }
    }

    /// Ink that follows the appearance it is drawn in (menu bar, popover, overlay).
    static func ink(_ h: Hues) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? h.inkDark : h.inkLight
        }
    }

    static let attention = ink(attentionHues)

    static func nsColor(for phase: Phase) -> NSColor { ink(hues(for: phase)) }
    static func color(for phase: Phase) -> Color { Color(nsColor: nsColor(for: phase)) }

    /// [head, tail]
    static func gradient(for phase: Phase) -> [Color] {
        let h = hues(for: phase)
        return [Color(nsColor: h.head), Color(nsColor: h.tail)]
    }

    static var attentionGradient: [Color] { [Color(nsColor: attentionHues.head), Color(nsColor: attentionHues.tail)] }

    /// Distance to move text down so its cap-height centre (digits, capitals) sits on the
    /// centre of its line box, which is what layout centres. Derived from the font metrics.
    static func opticalCentreOffset(_ font: NSFont) -> CGFloat {
        (font.ascender + font.descender) / 2 - font.capHeight / 2
    }
}

extension View {
    /// Aligns this text's cap-height centre (digits, capitals) with the centre of its
    /// neighbours in an HStack or ZStack, using the font's metrics.
    func capCentred(_ font: NSFont) -> some View {
        alignmentGuide(VerticalAlignment.center) { $0[.firstTextBaseline] - font.capHeight / 2 }
    }
}

/// Blur backdrop for SwiftUI content hosted in AppKit windows. With `cornerRadius`, the
/// blur itself is shaped with `maskImage` (the AppKit way), since a SwiftUI clip does not
/// reliably clip an NSVisualEffectView.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blending: NSVisualEffectView.BlendingMode = .behindWindow
    var cornerRadius: CGFloat? = nil

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.state = .active
        updateNSView(v, context: context)
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.blendingMode = blending
        v.maskImage = cornerRadius.map { Self.roundedMask(radius: $0) }
    }

    /// Stretchable rounded-rect mask: corners keep their radius at any size.
    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let img = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        img.resizingMode = .stretch
        return img
    }
}

/// Capsule button. Prominent: gradient fill (head at the top-left, tail at the bottom-right)
/// with a hairline top highlight and a soft tinted shadow. Secondary: neutral fill.
/// `minWidth` keeps the width steady when the title changes (Pause / Resume / Start focus).
struct PillButtonStyle: ButtonStyle {
    var tint: Color
    var colors: [Color] = []
    var prominent: Bool = true
    var large: Bool = false
    var minWidth: CGFloat = 0

    private var fill: [Color] { colors.isEmpty ? [tint, tint] : colors }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 17 : 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, large ? 28 : 20)
            .frame(minWidth: minWidth)
            .padding(.vertical, large ? 12 : 8)
            .background {
                if prominent {
                    Capsule().fill(LinearGradient(colors: fill, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(
                            Capsule().strokeBorder(
                                LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0)],
                                               startPoint: .top, endPoint: .center),
                                lineWidth: 0.75)
                        )
                        .shadow(color: (fill.last ?? tint).opacity(0.35), radius: large ? 10 : 5, x: 0, y: large ? 4 : 2)
                } else {
                    Capsule().fill(Color.primary.opacity(0.09))
                }
            }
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
