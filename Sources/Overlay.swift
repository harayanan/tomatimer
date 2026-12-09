import AppKit
import SwiftUI

struct PromptAction {
    let title: String
    let action: () -> Void
}

/// Content for both the full-screen overlay and the smaller centred card.
/// Return runs `primary`. Esc runs `escape`, which must be the safe choice (no state lost).
struct Prompt {
    var symbol: String
    var tint: Color
    /// Gradient [head, tail] for the badge and primary button. Empty: flat `tint`.
    var colors: [Color] = []
    var eyebrow: String
    var title: String
    var detail: String?
    var intention: Binding<String>?
    var primary: PromptAction
    var secondary: PromptAction?
    /// Small text links under the buttons.
    var links: [PromptAction] = []
    var escape: () -> Void
}

enum OverlayKind {
    case phaseEnd, away, drift, distraction
}

/// Borderless window that can take keyboard focus (Return / Esc).
final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class OverlayController {
    private var windows: [NSWindow] = []
    private(set) var kind: OverlayKind?
    /// The app that was in front before a prompt took focus; it gets focus back on dismiss.
    private var previousApp: NSRunningApplication?

    var isShowing: Bool { !windows.isEmpty }

    /// Dims and blurs every display; the prompt sits on the display under the pointer.
    func showFullscreen(_ prompt: Prompt, kind: OverlayKind) {
        rememberFrontApp()
        dismiss(animated: false, restoreFocus: false)
        self.kind = kind
        let target = Self.screenUnderPointer()
        for screen in NSScreen.screens {
            let isTarget = screen.frame == target.frame
            let root = FullscreenBackdrop(prompt: isTarget ? prompt : nil)
            let window = makeWindow(frame: screen.frame, content: root)
            window.hasShadow = false
            present(window, makeKey: isTarget)
        }
    }

    /// A floating card centred on the display under the pointer.
    func showCard(_ prompt: Prompt, kind: OverlayKind) {
        rememberFrontApp()
        dismiss(animated: false, restoreFocus: false)
        self.kind = kind
        let screen = Self.screenUnderPointer()
        let hosting = NSHostingView(rootView: CardView(prompt: prompt))
        let size = hosting.fittingSize
        let vf = screen.visibleFrame
        let frame = NSRect(
            x: vf.midX - size.width / 2,
            y: vf.midY - size.height / 2 + vf.height * 0.12,
            width: size.width,
            height: size.height
        )
        let window = makeWindow(frame: frame, content: CardView(prompt: prompt))
        window.hasShadow = true
        present(window, makeKey: true)
    }

    /// Close the prompt. By default the app the user was in gets keyboard focus back.
    func dismiss(animated: Bool = true, restoreFocus: Bool = true) {
        let closing = windows
        windows = []
        kind = nil
        guard !closing.isEmpty else { return }
        if restoreFocus {
            if let app = previousApp, !app.isTerminated, !app.isHidden, NSApp.isActive {
                app.activate(options: [])
            }
            previousApp = nil
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                for w in closing { w.animator().alphaValue = 0 }
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                for w in closing { w.orderOut(nil) }
            }
        } else {
            for w in closing { w.orderOut(nil) }
        }
    }

    // MARK: Helpers

    private func rememberFrontApp() {
        let front = NSWorkspace.shared.frontmostApplication
        // Keep the original app when one prompt replaces another.
        if let front, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
    }

    private func makeWindow<V: View>(frame: NSRect, content: V) -> NSWindow {
        let window = OverlayWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        let hosting = NSHostingView(rootView: content)
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        window.contentView = hosting
        window.setFrame(frame, display: false)
        return window
    }

    private func present(_ window: NSWindow, makeKey: Bool) {
        window.alphaValue = 0
        if makeKey {
            activateApp()
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
        windows.append(window)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            window.animator().alphaValue = 1
        }
    }

    private static func screenUnderPointer() -> NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

// MARK: - Views

struct FullscreenBackdrop: View {
    let prompt: Prompt?
    var showsBlur = true

    var body: some View {
        ZStack {
            if showsBlur {
                VisualEffect(material: .fullScreenUI)
                Color.black.opacity(0.35)
            }
            if let prompt {
                // Twilight: a soft glow and a faint gradient ring in the prompt's colours
                let c = prompt.colors.isEmpty ? [prompt.tint, prompt.tint] : prompt.colors
                RadialGradient(colors: [c[0].opacity(0.30), c[c.count - 1].opacity(0.10), .clear],
                               center: .center, startRadius: 0, endRadius: 520)
                Circle()
                    .stroke(AngularGradient(gradient: Gradient(colors: [c[c.count - 1], c[0], c[c.count - 1]]), center: .center),
                            lineWidth: 2)
                    .opacity(0.22)
                    .frame(width: 640, height: 640)
                PromptBody(prompt: prompt, large: true)
                    .frame(maxWidth: 560)
                    .padding(40)
            }
        }
        .ignoresSafeArea()
    }
}

struct CardView: View {
    let prompt: Prompt

    var body: some View {
        PromptBody(prompt: prompt, large: false)
            .frame(width: 420)
            .padding(.top, 28)
            // The last row is text: measure the bottom margin from its baseline, like the top
            // margin is measured from the badge edge.
            .padding(.bottom, prompt.links.isEmpty ? 28 : 28 - PromptBody.lineDescent(PromptBody.linkFont(large: false)))
            .padding(.horizontal, 24)
            .background(VisualEffect(material: .hudWindow, cornerRadius: 16))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
            )
    }
}

struct PromptBody: View {
    let prompt: Prompt
    let large: Bool
    /// Off for snapshots, so views render in their final state.
    static var animate = true
    /// Buttons and the text field ignore input for a moment after the prompt appears,
    /// so keystrokes meant for another app (Return, typing) don't trigger anything.
    static let armDelay: TimeInterval = 1.2
    @State private var appeared = !PromptBody.animate
    @State private var armed = !PromptBody.animate
    @State private var pulse = false

    private var badge: CGFloat { large ? 92 : 58 }
    private var linkFont: NSFont { Self.linkFont(large: large) }
    static func linkFont(large: Bool) -> NSFont { NSFont.systemFont(ofSize: large ? 15 : 12.5) }
    /// Space a single line of text takes below its baseline (line height minus ascender).
    static func lineDescent(_ font: NSFont) -> CGFloat {
        NSLayoutManager().defaultLineHeight(for: font) - font.ascender
    }
    private var gradient: [Color] { prompt.colors.isEmpty ? [prompt.tint, prompt.tint] : prompt.colors }

    var body: some View {
        VStack(spacing: large ? 18 : 12) {
            ZStack {
                Circle()
                    .stroke(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2)
                    .frame(width: badge, height: badge)
                    .scaleEffect(pulse ? 1.45 : 1)
                    .opacity(pulse ? 0 : (PromptBody.animate ? 0.9 : 0))
                Circle()
                    .fill(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        Circle().strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0)],
                                           startPoint: .top, endPoint: .center),
                            lineWidth: 1)
                    )
                    .frame(width: badge, height: badge)
                    .shadow(color: gradient[0].opacity(0.55), radius: large ? 24 : 12)
                CentredSymbol(name: prompt.symbol, size: large ? 38 : 22)
                    .foregroundStyle(Color.white)
            }
            .frame(width: badge, height: badge)          // shadow and pulse draw outside; the frame is the circle
            .padding(.bottom, large ? 10 : 6)            // same step as above the buttons
            Text(prompt.eyebrow.uppercased())
                .font(.system(size: large ? 13 : 11, weight: .semibold))
                .tracking(1.5)
                .padding(.leading, 1.5)                  // tracking also trails the last letter; balance it
                .foregroundStyle(prompt.tint)

            Text(prompt.title)
                .font(.system(size: large ? 50 : 24, weight: .bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.white)

            if let detail = prompt.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: large ? 19 : 14))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.white.opacity(0.72))
            }

            if let intention = prompt.intention {
                TextField("What will you work on next?", text: intention)
                    .textFieldStyle(.plain)
                    .font(.system(size: large ? 17 : 13))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.white)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: 420)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.10)))
                    .onSubmit { prompt.primary.action() }
                    .disabled(!armed)
            }

            HStack(spacing: 12) {
                if let secondary = prompt.secondary {
                    Button(secondary.title, action: secondary.action)
                        .buttonStyle(PillButtonStyle(tint: prompt.tint, prominent: false, large: large))
                }
                Button(prompt.primary.title, action: prompt.primary.action)
                    .buttonStyle(PillButtonStyle(tint: prompt.tint, colors: prompt.colors, large: large))
                    .keyboardShortcut(.defaultAction)
            }
            .disabled(!armed)
            .padding(.top, large ? 10 : 6)

            if !prompt.links.isEmpty {
                HStack(spacing: 10) {
                    ForEach(prompt.links.indices, id: \.self) { i in
                        if i > 0 {
                            Circle()                     // drawn dot on the cap-height centre line
                                .fill(Color.white.opacity(0.4))
                                .frame(width: large ? 4 : 3, height: large ? 4 : 3)
                        }
                        Button(prompt.links[i].title, action: prompt.links[i].action)
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.white.opacity(0.7))
                            .capCentred(linkFont)
                    }
                }
                .font(Font(linkFont as CTFont))
                .disabled(!armed)
                .padding(.top, 2)
            }
        }
        // Esc: always the safe choice. Active immediately. Kept out of the layout.
        .background(
            Button("", action: prompt.escape)
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.plain)
                .opacity(0)
                .accessibilityHidden(true)
        )
        .environment(\.colorScheme, .dark)
        .scaleEffect(appeared ? 1 : 0.94)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 12)
        .onAppear {
            guard Self.animate else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { appeared = true }
            withAnimation(.easeOut(duration: 1.8).repeatCount(3, autoreverses: false).delay(0.4)) { pulse = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.armDelay) { armed = true }
        }
    }
}
