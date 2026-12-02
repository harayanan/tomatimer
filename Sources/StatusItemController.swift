import AppKit
import SwiftUI
import Combine

/// Owns the menu bar item (pie glyph + countdown) and its popover.
/// Left-click starts, pauses or resumes the timer; right-click or ⌥-click opens the panel.
@MainActor
final class StatusItemController: NSObject {
    private let engine: TimerEngine
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()
    private var pulseTimer: Timer?
    private var pulseDim = false
    private var pulsesLeft = 0
    private var attention = false
    private var lastSignature = ""

    init(engine: TimerEngine, settings: Settings, onQuit: @escaping () -> Void) {
        self.engine = engine
        super.init()

        if let button = item.button {
            button.target = self
            button.action = #selector(handleClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
        }

        popover.behavior = .transient
        popover.animates = true
        let host = NSHostingController(rootView: PopoverView(engine: engine, settings: settings, onQuit: onQuit))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host

        engine.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        refresh()
    }

    /// Amber glyph while the user has drifted off. It pulses three times, then holds.
    func setAttention(_ on: Bool) {
        guard on != attention else { return }
        attention = on
        stopPulse()
        if on { pulseAttention() }
        lastSignature = ""
        refresh()
    }

    /// Three slow pulses (called on each new reminder), then steady.
    func pulseAttention() {
        guard attention else { return }
        stopPulse()
        pulsesLeft = 6
        let t = Timer(timeInterval: 0.8, target: self, selector: #selector(pulse), userInfo: nil, repeats: true)
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        pulseTimer = t
    }

    private func stopPulse() {
        pulseTimer?.invalidate()
        pulseTimer = nil
        pulseDim = false
        item.button?.alphaValue = 1
    }

    func closePopover() {
        popover.performClose(nil)
    }

    /// Open (or close) the panel. Anchored to `view` when given (the floating timer),
    /// otherwise to the menu bar item.
    func togglePanel(from view: NSView? = nil) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover(from: view)
        }
    }

    // MARK: Clicks

    @objc private func handleClick() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        let event = NSApp.currentEvent
        let wantsPanel = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.option) == true
            || event?.modifierFlags.contains(.control) == true
        if wantsPanel {
            showPopover()
        } else {
            engine.toggle()
            bump()
        }
    }

    private func showPopover(from view: NSView? = nil) {
        guard let anchor = view ?? item.button else { return }
        engine.refreshDay()
        activateApp()
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Brief dip so a click-to-pause gets visible feedback.
    private func bump() {
        guard let button = item.button, !attention else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.08
            button.animator().alphaValue = 0.45
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard let self, !self.attention else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                self.item.button?.animator().alphaValue = 1
            }, completionHandler: nil)
        }
    }

    @objc private func pulse() {
        guard pulsesLeft > 0 else { stopPulse(); return }
        pulsesLeft -= 1
        pulseDim.toggle()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.7
            item.button?.animator().alphaValue = pulseDim ? 0.35 : 1
        }
    }

    // MARK: Rendering

    private func refresh() {
        guard let button = item.button else { return }

        let showTime = engine.state != .idle
        let text = showTime ? engine.timeString : ""
        let fraction = engine.fractionRemaining
        let signature = "\(engine.phase)|\(engine.state)|\(text)|\(Int(fraction * 400))|\(attention)"
        guard signature != lastSignature else { return }
        lastSignature = signature

        button.image = MenuBarGlyph.image(
            state: engine.state, phase: engine.phase, fraction: fraction, attention: attention
        )

        if text.isEmpty {
            button.attributedTitle = NSAttributedString(string: "")
        } else {
            button.attributedTitle = MenuBarGlyph.title(text, paused: engine.state == .paused)
        }

        let intention = engine.intention.trimmingCharacters(in: .whitespaces)
        var tip = intention.isEmpty ? "Tomatimer" : "Working on: \(intention)"
        tip += "\nClick to \(engine.state == .running ? "pause" : (engine.state == .paused ? "resume" : "start")) · Right-click for options"
        button.toolTip = tip
    }
}

/// Menu bar artwork. 16 pt square glyphs, drawn at display resolution.
enum MenuBarGlyph {
    static let side: CGFloat = 16

    static func image(state: RunState, phase: Phase, fraction: Double, attention: Bool) -> NSImage {
        if attention && state != .running {
            // Same shape as the normal state, drawn in amber, so paused vs idle stays readable.
            return state == .paused
                ? paused(fraction: fraction, color: Theme.attention)
                : idle(color: Theme.attention)
        }
        switch state {
        case .running: return pie(fraction: fraction, color: Theme.nsColor(for: phase))
        case .paused: return paused(fraction: fraction)
        case .idle: return idle()
        }
    }

    /// Countdown text. Padded to five characters with a figure space (digit-wide) so the
    /// item keeps its width from 10:00 to 9:59 and the icons beside it don't shift.
    /// Uses the menu bar's own font size. The button centres the text's line box (ascender to
    /// descender), which puts digits (no descenders) above the icon's centre. The baseline
    /// offset moves the cap-height centre onto the line-box centre, so digits and icon share
    /// one axis. Derived from the font's metrics, so it holds for any menu bar font size.
    static var titleFont: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    }

    static func opticalCentreOffset(_ font: NSFont) -> CGFloat {
        -((font.ascender + font.descender) / 2 - font.capHeight / 2)
    }

    static func title(_ text: String, paused: Bool) -> NSAttributedString {
        var padded = text
        while padded.count < 5 { padded += "\u{2007}" }
        return NSAttributedString(string: " " + padded, attributes: [
            .font: titleFont,
            .baselineOffset: opticalCentreOffset(titleFont),
            .foregroundColor: paused ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ])
    }

    /// Outer ring + shrinking wedge (12 o'clock, clockwise) for the time left.
    static func pie(fraction: Double, color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let c = NSPoint(x: rect.midX, y: rect.midY)
            let ring = NSBezierPath(ovalIn: circleRect(c, 6.9))
            ring.lineWidth = 1.5
            color.setStroke()
            ring.stroke()

            color.withAlphaComponent(0.2).setFill()
            NSBezierPath(ovalIn: circleRect(c, 4.9)).fill()

            color.setFill()
            wedge(c, radius: 4.9, fraction: fraction)?.fill()
            return true
        }
    }

    /// Ring, faint remaining wedge, pause bars. Template (adapts to the menu bar) unless coloured.
    static func paused(fraction: Double, color: NSColor? = nil) -> NSImage {
        let ink = color ?? NSColor.black
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let c = NSPoint(x: rect.midX, y: rect.midY)
            let ring = NSBezierPath(ovalIn: circleRect(c, 6.9))
            ring.lineWidth = 1.5
            ink.setStroke()
            ring.stroke()

            ink.withAlphaComponent(0.22).setFill()
            wedge(c, radius: 4.9, fraction: fraction)?.fill()

            ink.setFill()
            for dx in [-1.75, 1.75] as [CGFloat] {
                NSBezierPath(roundedRect: NSRect(x: c.x + dx - 0.8, y: c.y - 2.75, width: 1.6, height: 5.5),
                             xRadius: 0.8, yRadius: 0.8).fill()
            }
            return true
        }
        img.isTemplate = color == nil
        return img
    }

    /// Small solid tomato: a slightly squashed body with the calyx cut out of its top, then
    /// two leaves and a stem drawn back in. Outline versions read as a ring at 16 px.
    /// Template unless coloured.
    static func idle(color: NSColor? = nil) -> NSImage {
        let ink = color ?? NSColor.black
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let c = NSPoint(x: 8, y: 6.4)
            let rx: CGFloat = 6.7, ry: CGFloat = 5.7
            let top = c.y + ry
            ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2)).fill()

            func leaf(dx: CGFloat, dy: CGFloat, w: CGFloat, h: CGFloat, angle: CGFloat) -> NSBezierPath {
                var t = AffineTransform(translationByX: c.x + dx, byY: top + dy)
                t.rotate(byDegrees: angle)
                let p = NSBezierPath(ovalIn: NSRect(x: -w / 2, y: -h / 2, width: w, height: h))
                p.transform(using: t)
                return p
            }
            let ctx = NSGraphicsContext.current
            ctx?.compositingOperation = .clear
            for (dx, angle) in [(-2.7, -18.0), (2.7, 18.0)] as [(CGFloat, CGFloat)] {
                leaf(dx: dx, dy: 0.2, w: 5.2, h: 2.6, angle: angle).fill()
            }
            ctx?.compositingOperation = .sourceOver
            for (dx, angle) in [(-2.7, -18.0), (2.7, 18.0)] as [(CGFloat, CGFloat)] {
                leaf(dx: dx, dy: 0.4, w: 4.4, h: 1.7, angle: angle).fill()
            }
            NSBezierPath(roundedRect: NSRect(x: c.x - 0.7, y: top, width: 1.4, height: 2.6), xRadius: 0.7, yRadius: 0.7).fill()
            return true
        }
        img.isTemplate = color == nil
        return img
    }

    private static func circleRect(_ c: NSPoint, _ r: CGFloat) -> NSRect {
        NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
    }

    private static func wedge(_ c: NSPoint, radius: CGFloat, fraction: Double) -> NSBezierPath? {
        guard fraction > 0.002 else { return nil }
        if fraction >= 0.998 { return NSBezierPath(ovalIn: circleRect(c, radius)) }
        let p = NSBezierPath()
        p.move(to: c)
        p.appendArc(withCenter: c, radius: radius, startAngle: 90, endAngle: 90 - 360 * CGFloat(fraction), clockwise: true)
        p.close()
        return p
    }
}

@MainActor
func activateApp() {
    if #available(macOS 14.0, *) {
        NSApp.activate()
    } else {
        NSApp.activate(ignoringOtherApps: true)
    }
}
