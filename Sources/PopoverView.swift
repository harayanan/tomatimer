import SwiftUI
import ServiceManagement

struct PopoverView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var settings: Settings
    var onQuit: () -> Void

    @State private var showSettings: Bool
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    init(engine: TimerEngine, settings: Settings, onQuit: @escaping () -> Void, showSettings: Bool = false) {
        _engine = ObservedObject(wrappedValue: engine)
        _settings = ObservedObject(wrappedValue: settings)
        self.onQuit = onQuit
        _showSettings = State(initialValue: showSettings)
    }

    private var tint: Color {
        engine.state == .paused ? Color.secondary : Theme.color(for: engine.phase)
    }

    /// Dial gradient [head, tail]; grey while paused.
    private var dialColors: [Color] {
        engine.state == .paused ? Self.pausedColors : Theme.gradient(for: engine.phase)
    }

    @Environment(\.colorScheme) private var scheme

    /// Opaque head: the cap is drawn over the ring's end, and two translucent greys would
    /// show a darker lens where they overlap.
    private static let pausedColors = [Color(nsColor: .systemGray), Color(nsColor: .systemGray)]

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.bottom, 14)
            if showSettings {
                settingsPanel
                    .transition(.opacity)
            } else {
                timerPanel
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 16)
        .frame(width: 300)
        .tint(Theme.color(for: .focus))   // toggles, menus and focus rings in the brand violet
    }

    private var timerPanel: some View {
        VStack(spacing: 0) {
            DialView(engine: engine, tint: tint, colors: dialColors)
                .frame(width: 214, height: 214)
                .background(glow)
                .padding(.bottom, 18)
            intentionField
                .padding(.bottom, 16)
            controls
                .padding(.bottom, 16)
            footer
        }
    }

    /// Soft light behind the dial in the phase colour: stronger in dark mode (the twilight
    /// look), faint in light mode so the panel stays native.
    private var glow: some View {
        RadialGradient(colors: [Theme.gradient(for: engine.phase)[0].opacity(scheme == .dark ? 0.30 : 0.10), .clear],
                       center: .center, startRadius: 40, endRadius: 170)
            .frame(width: 340, height: 340)
            .opacity(engine.state == .paused ? 0.4 : 1)
            .allowsHitTesting(false)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text(showSettings ? "Settings" : phaseLabel)
                .font(Font(Self.headerFont as CTFont))
                .foregroundStyle(showSettings ? Color.primary : tint)
                .capCentred(Self.headerFont)
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showSettings.toggle() }
            } label: {
                CentredSymbol(name: showSettings ? "xmark" : "slider.horizontal.3", size: 12)
            }
            .buttonStyle(CircleIconButtonStyle(size: 26))
            .help(showSettings ? "Close settings" : "Settings")
        }
    }

    private static let headerFont = NSFont.systemFont(ofSize: 12, weight: .semibold)

    private var phaseLabel: String {
        switch engine.phase {
        case .focus:
            let n = min(engine.cyclePosition + 1, max(1, settings.longBreakEvery))
            return "Focus · \(n) of \(settings.longBreakEvery)"
        case .shortBreak: return "Short break"
        case .longBreak: return "Long break"
        }
    }

    // MARK: Intention

    private var intentionField: some View {
        HStack(spacing: 8) {
            Image(systemName: "scope")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.secondary)
            TextField("What are you working on?", text: $engine.intention)
                .textFieldStyle(.plain)
                .font(Font(Self.fieldFont as CTFont))
                .onSubmit {
                    if engine.state != .running { engine.start() }
                }
                .capCentred(Self.fieldFont)
        }
        .frame(height: 17)          // the text field's line height; the cap-centred row sits in its middle
        .padding(.vertical, 9)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    private static let fieldFont = NSFont.systemFont(ofSize: 13)

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 16) {
            Button { engine.reset() } label: { CentredSymbol(name: "arrow.counterclockwise", size: 13) }
                .buttonStyle(CircleIconButtonStyle())
                .help("Reset this block")
            Button(primaryTitle) { engine.toggle() }
                .buttonStyle(PillButtonStyle(tint: Theme.color(for: engine.phase),
                                             colors: Theme.gradient(for: engine.phase), minWidth: 128))
                .help("Start or pause from anywhere with ⌃⌥P")
            Button { engine.skip() } label: { CentredSymbol(name: "forward.end.fill", size: 13) }
                .buttonStyle(CircleIconButtonStyle())
                .help("Skip to next phase")
        }
    }

    private var primaryTitle: String {
        switch engine.state {
        case .running: return "Pause"
        case .paused: return "Resume"
        case .idle: return engine.phase == .focus ? "Start focus" : "Start break"
        }
    }

    // MARK: Footer

    /// Left: where you are in this set of blocks (matches "Focus · n of N" in the header).
    /// Right: blocks finished today, with "End session" beside it when there is one to end.
    private var footer: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach(0..<max(1, settings.longBreakEvery), id: \.self) { i in
                    SessionPip(state: pipState(i), colors: Theme.gradient(for: .focus))
                }
            }
            .help("Blocks in this set")
            .animation(.easeInOut(duration: 0.25), value: engine.cyclePosition)
            Spacer(minLength: 8)
            if engine.sessionActive && engine.state != .running {
                Button("End session") { engine.endSession() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.secondary)
                    .capCentred(Self.footerFont)
                Circle()                    // a drawn dot sits on the cap-height centre line; "·" sits lower
                    .fill(Color.secondary.opacity(0.6))
                    .frame(width: 3, height: 3)
                    .padding(.horizontal, 7)
            }
            Text("\(engine.completedToday) today")
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
                .help("Focus blocks finished today")
                .capCentred(Self.footerFont)
        }
        .font(Font(Self.footerFont as CTFont))
        .frame(height: 16)
    }

    private static let footerFont = NSFont.systemFont(ofSize: 12)

    private func pipState(_ i: Int) -> SessionPip.Kind {
        if i < engine.cyclePosition { return .done }
        if i == engine.cyclePosition && engine.phase == .focus && engine.state != .idle { return .current }
        return .pending
    }

    // MARK: Settings

    private var settingsPanel: some View {
        VStack(spacing: 10) {
            SettingsGroup {
                stepperRow("Focus", value: $settings.focusMinutes, range: 5...120, step: 5, unit: "min")
                Divider().opacity(0.4)
                stepperRow("Short break", value: $settings.shortBreakMinutes, range: 1...30, step: 1, unit: "min")
                Divider().opacity(0.4)
                stepperRow("Long break", value: $settings.longBreakMinutes, range: 5...60, step: 5, unit: "min")
                Divider().opacity(0.4)
                stepperRow("Long break every", value: $settings.longBreakEvery, range: 2...8, step: 1, unit: "blocks")
            }
            SettingsGroup {
                stepperRow("Away after no input", value: $settings.awayMinutes, range: 5...60, step: 5, unit: "min")
                Divider().opacity(0.4)
                stepperRow("Remind every", value: $settings.reminderMinutes, range: 1...30, step: 1, unit: "min")
            }
            DistractionSettings(settings: settings)
            SettingsGroup {
                toggleRow("Floating timer", isOn: $settings.floatingTimer)
                Divider().opacity(0.4)
                toggleRow("Sounds", isOn: $settings.soundOn)
                Divider().opacity(0.4)
                toggleRow("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            NSSound.beep()
                        }
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                ))
            }
            HStack {
                Spacer()
                Button("Quit Tomatimer", action: onQuit)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.secondary)
            }
            .padding(.top, 2)
        }
    }

    private func stepperRow(_ label: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int, unit: String) -> some View {
        HStack(spacing: 8) {
            Text(label).font(Font(SettingsPanelFont.row as CTFont)).capCentred(SettingsPanelFont.row)
            Spacer()
            Text("\(value.wrappedValue) \(unit)")
                .font(Font(SettingsPanelFont.row as CTFont))
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
                .capCentred(SettingsPanelFont.row)
            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
                .controlSize(.small)
        }
        .frame(height: 24)
    }

    private func toggleRow(_ label: String, isOn: Binding<Bool>) -> some View {
        SettingsToggleRow(label: label, isOn: isOn)
    }
}

enum SettingsPanelFont {
    static let row = NSFont.systemFont(ofSize: 12)
}

// MARK: - Distraction list

private struct DistractionSettings: View {
    @ObservedObject var settings: Settings

    var body: some View {
        SettingsGroup {
            SettingsToggleRow(label: "Nudge on distracting apps", isOn: $settings.nudgeDistractions)
            Divider().opacity(0.4)
            if settings.distractingApps.isEmpty {
                Text("During focus, if one of these apps stays in front for 10 seconds, Tomatimer asks if you meant to switch.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } else {
                ForEach(settings.distractingApps, id: \.self) { id in
                    HStack(spacing: 8) {
                        if let icon = AppCatalog.icon(for: id) {
                            Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                        } else {
                            // App icons fill ~13 of 16 pt (the 824/1024 macOS icon grid); match that.
                            Image(systemName: "app.dashed")
                                .resizable()
                                .scaledToFit()
                                .foregroundStyle(Color.secondary)
                                .frame(width: 13, height: 13)
                                .frame(width: 16, height: 16)
                        }
                        Text(AppCatalog.name(for: id))
                            .font(Font(SettingsPanelFont.row as CTFont))
                            .capCentred(SettingsPanelFont.row)
                        Spacer()
                        Button {
                            settings.distractingApps.removeAll { $0 == id }
                        } label: {
                            CentredSymbol(name: "minus.circle.fill", size: 12, weight: .regular)
                                .foregroundStyle(Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                    }
                    .frame(height: 22)
                }
            }
            Divider().opacity(0.4)
            HStack {
                Menu {
                    let running = AppCatalog.runningApps(excluding: settings.distractingApps)
                    let suggested = AppCatalog.installedSuggestions(excluding: settings.distractingApps)
                        .filter { s in !running.contains { $0.id == s.id } }
                    if !running.isEmpty {
                        Section("Running now") {
                            ForEach(running) { app in
                                Button(app.name) { settings.distractingApps.append(app.id) }
                            }
                        }
                    }
                    if !suggested.isEmpty {
                        Section("Suggested") {
                            ForEach(suggested) { app in
                                Button(app.name) { settings.distractingApps.append(app.id) }
                            }
                        }
                    }
                } label: {
                    // Same columns as the app rows above: 16 pt icon slot, 8 pt gap, name.
                    HStack(spacing: 8) {
                        CentredSymbol(name: "plus", size: 12)
                            .frame(width: 16, height: 16)
                        Text("Add app")
                            .font(Font(SettingsPanelFont.row as CTFont))
                            .capCentred(SettingsPanelFont.row)
                    }
                    .foregroundStyle(.tint)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                Spacer()
            }
            .frame(height: 24)
        }
    }
}

// MARK: - Dial

/// Countdown dial: a gradient ring for the time left (shrinks clockwise back to 12 o'clock)
/// with a raised cap at its leading end, over a faint track and a soft bloom. The time is
/// centred on the ring by its cap height; caption and "+5 min" hang below it, so they never
/// move the digits. Click to start, pause or resume. Only the ring animates.
struct DialView: View {
    @ObservedObject var engine: TimerEngine
    var tint: Color
    /// [head, tail]
    var colors: [Color]
    @State private var hovering = false
    /// Animated copy of `fraction`, so a per-second tick glides and a reset eases back.
    @State private var shown: Double
    @Environment(\.colorScheme) private var scheme

    private let line: CGFloat = 14
    private static let digitFont = NSFont.monospacedDigitSystemFont(ofSize: 48, weight: .medium)

    init(engine: TimerEngine, tint: Color, colors: [Color]) {
        _engine = ObservedObject(wrappedValue: engine)
        self.tint = tint
        self.colors = colors
        _shown = State(initialValue: engine.state == .idle ? 1 : engine.fractionRemaining)
    }

    private var fraction: Double {
        engine.state == .idle ? 1 : engine.fractionRemaining
    }

    private var head: Color { colors.first ?? tint }
    private var tail: Color { colors.last ?? tint }
    /// Idle shows the full ring, quieter, as "ready".
    private var ringOpacity: Double { engine.state == .idle ? 0.55 : 1 }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = size / 2 - line / 2
            let capHeight = Self.digitFont.capHeight
            ZStack {
                // Track
                // Track. Every ring is inset by half the line width, so its centreline sits at
                // `radius` (the same radius the cap uses) and the stroke stays inside the frame.
                Circle()
                    .inset(by: line / 2)
                    .stroke(tail.opacity(scheme == .dark ? 0.22 : 0.18), lineWidth: line)

                // Bloom under the ring (stronger in dark mode)
                ring
                    .blur(radius: 9)
                    .opacity((scheme == .dark ? 0.75 : 0.35) * ringOpacity)

                ring.opacity(ringOpacity)

                // Raised cap at the leading end, as on activity rings. Not shown when idle:
                // the full ring has no leading end.
                if shown > 0.004 && engine.state != .idle {
                    Circle()
                        .fill(head)
                        .frame(width: line, height: line)
                        .shadow(color: Color.black.opacity(scheme == .dark ? 0.30 : 0.16), radius: 1.5, x: 0, y: 0)
                        .offset(y: -radius)
                        .rotationEffect(.degrees(360 * shown))
                        .opacity(ringOpacity)
                }

                // Time, centred on the ring by its digits (no implicit animation: no cross-fade)
                Text(engine.timeString)
                    .font(Font(Self.digitFont as CTFont))
                    .foregroundStyle(engine.state == .paused ? Color.secondary : Color.primary)
                    .capCentred(Self.digitFont)

                // Caption and "+5 min" below the digits
                VStack(spacing: 8) {
                    centreCaption
                        .frame(height: 16)
                        .animation(.easeOut(duration: 0.15), value: hovering)
                    addTimeChip
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, size / 2 + capHeight / 2 + 10)
            }
            .frame(width: size, height: size)
        }
        .contentShape(Circle())
        .onHover { hovering = $0 }
        .onTapGesture { engine.toggle() }
        .help(engine.state == .running ? "Click to pause" : "Click to start")
        .onChange(of: fraction) { target in
            let small = abs(target - shown) < 0.05
            withAnimation(small ? .linear(duration: 1.0) : .easeInOut(duration: 0.45)) { shown = target }
        }
        .onAppear { shown = fraction }
    }

    /// Running or paused: gradient from tail (12 o'clock) to head (leading end), starting a
    /// few degrees before 12 so the round tail cap takes the tail colour. Idle (full ring, no
    /// leading end): a diagonal gradient, so there is no colour seam at 12 o'clock.
    private var ring: some View {
        Circle()
            .inset(by: line / 2)
            .trim(from: 0, to: shown)
            .stroke(ringStyle, style: StrokeStyle(lineWidth: line, lineCap: .round))
            .rotationEffect(.degrees(-90))
    }

    private var ringStyle: AnyShapeStyle {
        if engine.state == .idle {
            // Drawn before the -90 degree rotation: top-trailing ends up top-leading.
            return AnyShapeStyle(LinearGradient(colors: [head, tail], startPoint: .topTrailing, endPoint: .bottomLeading))
        }
        return AnyShapeStyle(AngularGradient(
            gradient: Gradient(colors: [tail, head]),
            center: .center,
            startAngle: .degrees(-8),
            endAngle: .degrees(max(360 * shown, 1))
        ))
    }

    @ViewBuilder
    private var centreCaption: some View {
        if hovering {
            Label(engine.state == .running ? "Pause" : (engine.state == .paused ? "Resume" : "Start"),
                  systemImage: engine.state == .running ? "pause.fill" : "play.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .transition(.opacity)
        } else {
            Text(captionText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.secondary)
                .transition(.opacity)
        }
    }

    /// "+5 min" while a timer is running or paused. Keeps its space when idle so nothing shifts.
    private var addTimeChip: some View {
        Button { engine.addTime(minutes: 5) } label: {
            Text("+5 min")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .help("Add 5 minutes to this block")
        .opacity(engine.state == .idle ? 0 : 1)
        .disabled(engine.state == .idle)
    }

    private var captionText: String {
        switch engine.state {
        case .running:
            guard let end = engine.endsAt else { return "" }
            return "until \(Self.clock.string(from: end))"
        case .paused:
            return "paused"
        case .idle:
            return engine.phase == .focus ? "ready to focus" : "break is ready"
        }
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()
}

// MARK: - Small pieces

/// Solid shapes only (thin rings blur at this size). Done: gradient dot. Current: a wider
/// gradient capsule, like a page indicator. Pending: faint dot.
private struct SessionPip: View {
    enum Kind { case done, current, pending }
    let state: Kind
    let colors: [Color]

    var body: some View {
        Capsule()
            .fill(state == .pending
                  ? AnyShapeStyle(Color.primary.opacity(0.16))
                  : AnyShapeStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)))
            .opacity(state == .current ? 0.9 : 1)
            .frame(width: state == .current ? 16 : 7, height: 7)
    }
}

private struct SettingsToggleRow: View {
    let label: String
    @Binding var isOn: Bool

    /// The mini switch's frame is taller than its visible body (AppKit alignment insets:
    /// 1 pt at the bottom), so centring the frame leaves the body high. This moves the row's
    /// centre line to the body's centre.
    @MainActor static let switchBodyOffset: CGFloat = {
        let s = NSSwitch(); s.controlSize = .mini
        let i = s.alignmentRectInsets
        return (i.top - i.bottom) / 2
    }()

    var body: some View {
        HStack {
            Text(label).font(Font(SettingsPanelFont.row as CTFont)).capCentred(SettingsPanelFont.row)
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .alignmentGuide(VerticalAlignment.center) { $0.height / 2 + Self.switchBodyOffset }
        }
        .frame(height: 24)
    }
}

private struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 4) { content }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
    }
}
