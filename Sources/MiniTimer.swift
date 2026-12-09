import AppKit
import SwiftUI
import Combine

/// Small floating pill (pie + countdown) that stays above other windows on every Space.
/// Useful when the menu bar is crowded and the item is hidden behind the notch.
/// Left-click starts/pauses/resumes, right-click opens the panel, drag to move.
@MainActor
final class MiniTimerController: NSObject {
    private let engine: TimerEngine
    private let settings: Settings
    private var panel: NSPanel?
    private var wantVisible = false
    private let model = MiniTimerModel()
    private var cancellables = Set<AnyCancellable>()

    var onClick: (() -> Void)?
    var onRightClick: ((NSView) -> Void)?

    static let size = NSSize(width: 92, height: 30)
    private static let originKey = "miniTimerOrigin"

    init(engine: TimerEngine, settings: Settings) {
        self.engine = engine
        self.settings = settings
        super.init()

        Publishers.CombineLatest3(engine.$state, engine.$sessionActive, settings.$floatingTimer)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state, active, enabled in
                self?.setVisible(enabled && (active || state != .idle))
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    /// Amber glyph while a drift reminder is active (mirrors the menu bar item).
    func setAttention(_ on: Bool) {
        model.attention = on
    }

    private func setVisible(_ visible: Bool) {
        wantVisible = visible
        if visible {
            let p = panel ?? makePanel()
            panel = p
            if !p.isVisible {
                p.setFrameOrigin(Self.validOrigin(Self.savedOrigin()))
                p.alphaValue = 0
                p.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { $0.duration = 0.25; p.animator().alphaValue = 1 }
            }
        } else if let p = panel, p.isVisible {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.2; p.animator().alphaValue = 0 }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                if self?.wantVisible == false { p.orderOut(nil) }
            }
        }
    }

    @objc private func screensChanged() {
        guard let p = panel, p.isVisible else { return }
        p.setFrameOrigin(Self.validOrigin(p.frame.origin))
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false

        let container = MiniTimerContainer(frame: NSRect(origin: .zero, size: Self.size))
        container.onClick = { [weak self] in self?.onClick?() }
        container.onRightClick = { [weak self] view in self?.onRightClick?(view) }
        container.toolTip = "Click to start or pause · Right-click for the panel · Drag to move"
        container.onMoved = { origin in
            UserDefaults.standard.set(NSStringFromPoint(origin), forKey: Self.originKey)
        }
        let hosting = NSHostingView(rootView: MiniTimerView(engine: engine, model: model))
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        p.contentView = container
        p.invalidateShadow()
        return p
    }

    private static func savedOrigin() -> NSPoint? {
        guard let s = UserDefaults.standard.string(forKey: originKey) else { return nil }
        return NSPointFromString(s)
    }

    /// Saved origin if it is still on a screen, otherwise top-right of the main screen.
    private static func validOrigin(_ origin: NSPoint?) -> NSPoint {
        if let o = origin {
            let rect = NSRect(origin: o, size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect.insetBy(dx: 10, dy: 10)) }) {
                return o
            }
        }
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSPoint(x: vf.maxX - size.width - 14, y: vf.maxY - size.height - 10)
    }
}

/// Takes all mouse events for the pill: click, right-click, drag to move.
final class MiniTimerContainer: NSView {
    var onClick: (() -> Void)?
    var onRightClick: ((NSView) -> Void)?
    var onMoved: ((NSPoint) -> Void)?

    private var downScreenPoint: NSPoint = .zero
    private var downOrigin: NSPoint = .zero
    private var dragging = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?(self)
            return
        }
        downScreenPoint = NSEvent.mouseLocation
        downOrigin = window?.frame.origin ?? .zero
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        let dx = p.x - downScreenPoint.x, dy = p.y - downScreenPoint.y
        if !dragging && hypot(dx, dy) < 3 { return }
        dragging = true
        window?.setFrameOrigin(NSPoint(x: downOrigin.x + dx, y: downOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return }
        if dragging {
            if let o = window?.frame.origin { onMoved?(o) }
        } else {
            onClick?()
        }
        dragging = false
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(self)
    }
}

@MainActor
final class MiniTimerModel: ObservableObject {
    @Published var attention = false
}

struct MiniTimerView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var model: MiniTimerModel

    var body: some View {
        HStack(spacing: 6) {
            glyph
            Text(engine.state == .idle ? TimerEngine.format(engine.currentDuration) : engine.timeString)
                .font(Font(Self.digitFont as CTFont))
                .monospacedDigit()
                .foregroundStyle(engine.state == .running ? Color.primary : Color.secondary)
                .capCentred(Self.digitFont)
                // Fixed to the width of "00:00" so the glyph does not move when a digit drops off;
                // right-aligned like a clock, so minutes and seconds keep their places too.
                .frame(width: Self.digitsWidth, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .frame(width: MiniTimerController.size.width, height: MiniTimerController.size.height)
        .background(VisualEffect(material: .hudWindow, blending: .behindWindow,
                                    cornerRadius: MiniTimerController.size.height / 2, cornerStyle: .circular))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
    }

    /// SF Rounded, medium, monospaced digits.
    private static let digitFont: NSFont = {
        let base = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: rounded, size: 13) ?? base
    }()

    private static let digitsWidth: CGFloat =
        NSAttributedString(string: "00:00", attributes: [.font: digitFont]).size().width

    private var glyph: some View {
        let img = MenuBarGlyph.image(state: engine.state, phase: engine.phase,
                                     fraction: engine.fractionRemaining, attention: model.attention)
        return Image(nsImage: img)
            .renderingMode(img.isTemplate ? .template : .original)
            .foregroundStyle(Color.primary)
            .frame(width: 16, height: 16)
    }
}
