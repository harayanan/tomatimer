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
    }

    private var timerPanel: some View {
        VStack(spacing: 0) {
            DialView(engine: engine, tint: tint)
                .frame(width: 196, height: 196)
                .padding(.bottom, 18)
            intentionField
                .padding(.bottom, 16)
            controls
                .padding(.bottom, 16)
            footer
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text(showSettings ? "Settings" : phaseLabel)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(showSettings ? Color.primary : tint)
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showSettings.toggle() }
            } label: {
                Image(systemName: showSettings ? "xmark" : "slider.horizontal.3")
            }
            .buttonStyle(CircleIconButtonStyle(size: 26))
            .help(showSettings ? "Close settings" : "Settings")
        }
    }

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
                .font(.system(size: 13))
                .onSubmit {
                    if engine.state != .running { engine.start() }
                }
        }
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

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 16) {
            Button { engine.reset() } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(CircleIconButtonStyle())
                .help("Reset this block")
            Button(primaryTitle) { engine.toggle() }
                .buttonStyle(PillButtonStyle(tint: Theme.color(for: engine.phase), minWidth: 128))
            Button { engine.skip() } label: { Image(systemName: "forward.end.fill") }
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

    private var footer: some View {
        HStack(spacing: 5) {
            ForEach(0..<max(1, settings.longBreakEvery), id: \.self) { i in
                SessionPip(state: pipState(i))
            }
            Text("\(engine.completedToday) today")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
                .padding(.leading, 6)
            Spacer()
            if engine.sessionActive && engine.state != .running {
                Button("End session") { engine.endSession() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.secondary)
            } else {
                Text("⌃⌥P")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.secondary.opacity(0.7))
                    .help("Start or pause from anywhere")
            }
        }
    }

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
            Text(label).font(.system(size: 12))
            Spacer()
            Text("\(value.wrappedValue) \(unit)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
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
                            Image(systemName: "app.dashed")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.secondary)
                                .frame(width: 16, height: 16)
                        }
                        Text(AppCatalog.name(for: id)).font(.system(size: 12))
                        Spacer()
                        Button {
                            settings.distractingApps.removeAll { $0 == id }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 12))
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
                    Label("Add app", systemImage: "plus")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Spacer()
            }
            .frame(height: 24)
        }
    }
}

// MARK: - Dial

/// Large countdown dial: quarter ticks, an arc for the time left (shrinks clockwise
/// back to 12 o'clock), and a knob at its leading edge. Click to pause or resume.
/// Only the arc and knob animate; the digits change in place.
struct DialView: View {
    @ObservedObject var engine: TimerEngine
    var tint: Color
    @State private var hovering = false
    /// Animated copy of `fraction`, so a per-second tick glides and a reset eases back.
    @State private var shown: Double
    @Environment(\.colorScheme) private var scheme

    private let line: CGFloat = 13

    init(engine: TimerEngine, tint: Color) {
        _engine = ObservedObject(wrappedValue: engine)
        self.tint = tint
        _shown = State(initialValue: engine.state == .idle ? 1 : engine.fractionRemaining)
    }

    private var fraction: Double {
        engine.state == .idle ? 1 : engine.fractionRemaining
    }

    private var arcColor: Color {
        engine.state == .idle ? tint.opacity(0.35) : tint
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = size / 2 - line / 2
            ZStack {
                // Track
                Circle()
                    .stroke(tint.opacity(scheme == .dark ? 0.14 : 0.10), lineWidth: line)

                // Twelve ticks, longer at the quarters
                ForEach(0..<12, id: \.self) { i in
                    let major = i % 3 == 0
                    Capsule()
                        .fill(Color.primary.opacity(major ? 0.22 : 0.13))
                        .frame(width: major ? 2 : 1.5, height: major ? 7 : 5)
                        .offset(y: -(radius - line / 2 - (major ? 9 : 8)))
                        .rotationEffect(.degrees(Double(i) * 30))
                }

                // Remaining-time arc
                Circle()
                    .trim(from: 0, to: shown)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: shown >= 0.999 || engine.state == .idle
                                               ? [arcColor, arcColor] : [arcColor.opacity(0.6), arcColor]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * max(shown, 0.01))
                        ),
                        style: StrokeStyle(lineWidth: line, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                // Knob at the arc's leading edge
                if engine.state != .idle && shown > 0.004 {
                    Circle()
                        .fill(Color.white)
                        .frame(width: line - 4, height: line - 4)
                        .shadow(color: Color.black.opacity(0.25), radius: 1.5, y: 0.5)
                        .offset(y: -radius)
                        .rotationEffect(.degrees(360 * shown))
                }

                // Centre read-out (no implicit animation here, so digits never cross-fade)
                VStack(spacing: 4) {
                    Text(engine.timeString)
                        .font(.system(size: 46, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(engine.state == .paused ? Color.secondary : Color.primary)
                    centreCaption
                        .frame(height: 16)
                        .animation(.easeOut(duration: 0.15), value: hovering)
                    addTimeChip
                        .padding(.top, 4)
                }
                .padding(.top, 22)  // balance the chip so the digits sit at the visual centre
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

private struct SessionPip: View {
    enum Kind { case done, current, pending }
    let state: Kind

    var body: some View {
        let red = Theme.color(for: .focus)
        ZStack {
            switch state {
            case .done:
                Circle().fill(red)
            case .current:
                Circle().strokeBorder(red, lineWidth: 1.5)
                Circle().fill(red).padding(2.5)
            case .pending:
                Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 1.2)
            }
        }
        .frame(width: 9, height: 9)
    }
}

private struct SettingsToggleRow: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(label).font(.system(size: 12))
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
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
