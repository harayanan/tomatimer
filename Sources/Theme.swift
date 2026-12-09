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
    /// Match the SwiftUI shape drawn over it: RoundedRectangle defaults to .continuous,
    /// Capsule to .circular. A mismatch shows as seam dots where the curves differ.
    var cornerStyle: RoundedCornerStyle = .continuous

    func makeNSView(context: Context) -> ShapedEffectView {
        let v = ShapedEffectView()
        v.state = .active
        updateNSView(v, context: context)
        return v
    }

    func updateNSView(_ v: ShapedEffectView, context: Context) {
        v.material = material
        v.blendingMode = blending
        v.cornerRadius = cornerRadius
        v.cornerStyle = cornerStyle
    }
}

/// Visual effect view masked to a rounded rect drawn at its exact size on every layout,
/// with the same path SwiftUI uses for the clip and border above it.
final class ShapedEffectView: NSVisualEffectView {
    var cornerRadius: CGFloat? { didSet { if oldValue != cornerRadius { needsLayout = true } } }
    var cornerStyle: RoundedCornerStyle = .continuous { didSet { needsLayout = true } }

    override func layout() {
        super.layout()
        guard let r = cornerRadius, bounds.width > 0, bounds.height > 0 else {
            maskImage = nil; layer?.masksToBounds = false; return
        }
        // The layer clip also covers what the material draws outside the mask (its edge line).
        wantsLayer = true
        layer?.cornerRadius = min(r, bounds.height / 2, bounds.width / 2)
        layer?.cornerCurve = cornerStyle == .continuous ? .continuous : .circular
        layer?.masksToBounds = true
        let style = cornerStyle
        maskImage = NSImage(size: bounds.size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.addPath(RoundedRectangle(cornerRadius: r, style: style).path(in: rect).cgPath)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            return true
        }
    }
}

/// SF Symbol centred on its ink, for symbols shown alone (in a circle button or badge).
/// A symbol's image box is built for sitting on a text baseline, so its ink is not always
/// centred in the box (slider.horizontal.3 and forward.end.fill sit about 0.7 pt low).
/// Draws the AppKit symbol image and offsets it by its ink, measured once from a rasterised copy.
struct CentredSymbol: View {
    let name: String
    let size: CGFloat
    var weight: NSFont.Weight = .semibold

    var body: some View {
        if let m = Self.measure(name, size, weight) {
            Image(nsImage: m.image)
                .renderingMode(.template)
                .offset(x: m.offset.width, y: m.offset.height)
                .frame(width: m.ink.width, height: m.ink.height)   // lay out by the ink, not the image box
        } else {
            Image(systemName: name).font(.system(size: size, weight: Font.Weight(weight)))
        }
    }

    private struct Measured { let image: NSImage; let offset: CGSize; let ink: CGSize }
    @MainActor private static var cache: [String: Measured] = [:]

    @MainActor private static func measure(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight) -> Measured? {
        let key = "\(name)|\(size)|\(weight.rawValue)"
        if let m = cache[key] { return m }
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        img.isTemplate = true
        var offset = CGSize.zero
        var ink = img.size
        let scale: CGFloat = 4
        let w = Int(ceil(img.size.width * scale)), h = Int(ceil(img.size.height * scale))
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            rep.size = img.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            img.draw(in: NSRect(origin: .zero, size: img.size))
            NSGraphicsContext.restoreGraphicsState()
            var minX = w, maxX = -1, minY = h, maxY = -1
            for y in 0..<h {
                for x in 0..<w where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
            if maxX >= 0 {   // bitmap rows run top-down, like SwiftUI
                let inkX = CGFloat(minX + maxX + 1) / 2 / scale, inkY = CGFloat(minY + maxY + 1) / 2 / scale
                offset = CGSize(width: img.size.width / 2 - inkX, height: img.size.height / 2 - inkY)
                ink = CGSize(width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale)
            }
        }
        let m = Measured(image: img, offset: offset, ink: ink)
        cache[key] = m
        return m
    }
}

extension Font.Weight {
    init(_ w: NSFont.Weight) {
        switch w {
        case .ultraLight: self = .ultraLight
        case .thin: self = .thin
        case .light: self = .light
        case .medium: self = .medium
        case .semibold: self = .semibold
        case .bold: self = .bold
        case .heavy: self = .heavy
        case .black: self = .black
        default: self = .regular
        }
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
        let font = NSFont.systemFont(ofSize: large ? 17 : 13, weight: .semibold)
        return configuration.label
            .font(Font(font as CTFont))
            .lineLimit(1)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .capCentred(font)
            .padding(.horizontal, large ? 28 : 20)
            .frame(minWidth: minWidth)
            .frame(height: large ? 44 : 34)     // small matches the 34 pt circle buttons beside it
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
