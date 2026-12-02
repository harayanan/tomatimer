import AppKit
import SwiftUI
import Combine

@main
enum TomatimerMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot") {
            app.setActivationPolicy(.prohibited)
            Snapshot.run(outDir: i + 1 < args.count ? args[i + 1] : "snapshots")
            exit(0)
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settings: Settings!
    private var engine: TimerEngine!
    private var status: StatusItemController!
    private var monitor: AttentionMonitor!
    private var distractions: DistractionMonitor!
    private var mini: MiniTimerController!
    private var overlay: OverlayController!
    private var hotKey: HotKey?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings = Settings()
        engine = TimerEngine(settings: settings)
        overlay = OverlayController()
        status = StatusItemController(engine: engine, settings: settings) {
            NSApp.terminate(nil)
        }
        monitor = AttentionMonitor(engine: engine, settings: settings)
        distractions = DistractionMonitor(engine: engine, settings: settings)
        mini = MiniTimerController(engine: engine, settings: settings)

        engine.onTick = { [weak self] in self?.monitor.tick() }
        engine.onPhaseFinished = { [weak self] phase in self?.phaseFinished(phase) }
        monitor.onReturn = { [weak self] away in self?.showAwayCard(away) }
        monitor.onDrift = { [weak self] in self?.showDriftCard() }
        monitor.onDriftActiveChanged = { [weak self] on in
            self?.status.setAttention(on)
            self?.mini.setAttention(on)
        }
        monitor.onSessionIdleEnd = { [weak self] in self?.endSessionQuietly() }
        distractions.onNudge = { [weak self] app in self?.showDistractionCard(app) }
        mini.onClick = { [weak self] in self?.engine.toggle() }
        mini.onRightClick = { [weak self] view in self?.status.togglePanel(from: view) }

        hotKey = HotKey(keyCode: HotKey.defaultKeyCode, modifiers: HotKey.defaultModifiers) { [weak self] in
            self?.engine.toggle()
        }

        // Starting a timer by any route clears stale prompts. Cards that belong to a running
        // timer (away, distraction) stay until answered.
        engine.$state
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self, state == .running,
                      self.overlay.kind != .away, self.overlay.kind != .distraction else { return }
                self.overlay.dismiss()
            }
            .store(in: &cancellables)

        // New day: refresh the count and, if nothing is running, start the day fresh.
        NotificationCenter.default.addObserver(
            self, selector: #selector(dayChanged), name: .NSCalendarDayChanged, object: nil
        )
    }

    @objc private func dayChanged() {
        engine.refreshDay()
        if engine.state == .idle && engine.sessionActive { endSessionQuietly() }
    }

    /// End the session without asking: after an hour with nobody at the Mac, or at midnight.
    private func endSessionQuietly() {
        overlay.dismiss(restoreFocus: false)
        engine.endSession()
    }

    // MARK: Prompts

    /// Full screen normally; a card when the mic or camera is in use (probably a call).
    private func present(_ prompt: Prompt, sound: String) {
        status.closePopover()
        if MediaActivity.inCall {
            overlay.showCard(prompt, kind: .phaseEnd)
        } else {
            play(sound)
            overlay.showFullscreen(prompt, kind: .phaseEnd)
        }
    }

    private func phaseFinished(_ finished: Phase) {
        let away = monitor.currentAwayDuration()
        // Gone for an hour or more (lid closed, left for the day): nobody to prompt.
        if away >= AttentionMonitor.sessionIdleLimit {
            endSessionQuietly()
            return
        }
        let wasAway = away >= TimeInterval(settings.awayMinutes * 60)
        let close = PromptAction(title: "Close") { [weak self] in self?.overlay.dismiss() }
        let skipBreakAndStart: () -> Void = { [weak self] in
            self?.engine.skip()
            self?.engine.start()
        }

        if finished == .focus {
            let next = engine.phase
            let minutes = Int(engine.currentDuration / 60)
            let count = engine.completedToday
            if wasAway {
                // The break already happened while they were away; offer the next block first.
                present(Prompt(
                    symbol: "target",
                    tint: Theme.color(for: .focus), colors: Theme.gradient(for: .focus),
                    eyebrow: "Block finished while you were away · \(count) today",
                    title: "Start the next block?",
                    detail: "You were away \(Self.minutesText(away)).",
                    intention: intentionBinding(),
                    primary: PromptAction(title: "Start focus", action: skipBreakAndStart),
                    secondary: PromptAction(title: "Take the break") { [weak self] in self?.engine.start() },
                    links: [close],
                    escape: { [weak self] in self?.overlay.dismiss() }
                ), sound: "Glass")
                return
            }
            present(Prompt(
                symbol: next == .longBreak ? "cup.and.saucer.fill" : "leaf.fill",
                tint: Theme.color(for: next), colors: Theme.gradient(for: next),
                eyebrow: "Focus complete · \(count) today",
                title: next == .longBreak ? "Take a \(minutes)-minute long break" : "Take a \(minutes)-minute break",
                detail: "Stand up, drink water, look at something far away.",
                intention: nil,
                primary: PromptAction(title: "Start break") { [weak self] in self?.engine.start() },
                secondary: PromptAction(title: "Focus 5 more min") { [weak self] in
                    self?.engine.startExtraFocus(minutes: 5)
                },
                links: [PromptAction(title: "Skip break", action: skipBreakAndStart), close],
                escape: { [weak self] in self?.overlay.dismiss() }
            ), sound: "Glass")
        } else {
            present(Prompt(
                symbol: "target",
                tint: Theme.color(for: .focus), colors: Theme.gradient(for: .focus),
                eyebrow: "Break over",
                title: "Back to work",
                detail: nil,
                intention: intentionBinding(),
                primary: PromptAction(title: "Start focus") { [weak self] in self?.engine.start() },
                secondary: PromptAction(title: "5 more minutes") { [weak self] in
                    self?.engine.startExtraBreak(minutes: 5)
                },
                links: [PromptAction(title: "Done for today") { [weak self] in
                    self?.engine.endSession()
                    self?.overlay.dismiss()
                }],
                escape: { [weak self] in self?.overlay.dismiss() }
            ), sound: "Hero")
        }
    }

    /// Back after no input for a while, with the block still running. Reading or thinking
    /// away from the keyboard is common, so the default keeps the time as focus.
    private func showAwayCard(_ away: TimeInterval) {
        guard !overlay.isShowing else { return }
        let minutes = max(1, Int((away / 60).rounded()))
        let intention = engine.intention.trimmingCharacters(in: .whitespaces)
        play("Tink")
        overlay.showCard(Prompt(
            symbol: "arrow.uturn.backward",
            tint: Theme.color(for: .focus), colors: Theme.gradient(for: .focus),
            eyebrow: "Welcome back",
            title: "No input for \(minutes) min",
            detail: intention.isEmpty
                ? "The timer kept running. \(engine.timeString) left."
                : "\(intention) · \(engine.timeString) left",
            intention: nil,
            primary: PromptAction(title: "I was working") { [weak self] in self?.overlay.dismiss() },
            secondary: PromptAction(title: "Add back \(minutes) min") { [weak self] in
                self?.engine.addTime(minutes: minutes)
                self?.overlay.dismiss()
            },
            links: [
                PromptAction(title: "Pause timer") { [weak self] in
                    self?.engine.pause()
                    self?.overlay.dismiss()
                },
                PromptAction(title: "Restart block") { [weak self] in
                    self?.overlay.dismiss()
                    self?.engine.restartPhase()
                },
            ],
            escape: { [weak self] in self?.overlay.dismiss() }
        ), kind: .away)
    }

    private func showDriftCard() {
        status.pulseAttention()
        if overlay.isShowing && overlay.kind == .phaseEnd { return }
        let paused = engine.state == .paused
        let intention = engine.intention.trimmingCharacters(in: .whitespaces)
        if !MediaActivity.inCall { play("Tink") }
        let later: () -> Void = { [weak self] in
            self?.monitor.snooze()
            self?.overlay.dismiss()
        }
        overlay.showCard(Prompt(
            symbol: "bell.fill",
            tint: Color(nsColor: Theme.attention), colors: Theme.attentionGradient,
            eyebrow: paused ? "Timer paused" : "No timer running",
            title: paused ? "Resume your focus block?" : "Start the next focus block?",
            detail: intention.isEmpty ? nil : "Next: \(intention)",
            intention: nil,
            primary: PromptAction(title: paused ? "Resume" : "Start focus") { [weak self] in
                guard let self else { return }
                if self.engine.phase != .focus && self.engine.state == .idle { self.engine.skip() }
                self.engine.start()
            },
            secondary: PromptAction(title: "Remind me later", action: later),
            links: [PromptAction(title: "Done for today") { [weak self] in
                self?.engine.endSession()
                self?.overlay.dismiss()
            }],
            escape: later
        ), kind: .drift)
    }

    /// A distracting app stayed in front during a focus block.
    private func showDistractionCard(_ app: NSRunningApplication) {
        guard !overlay.isShowing else { return }
        let name = app.localizedName ?? "another app"
        let intention = engine.intention.trimmingCharacters(in: .whitespaces)
        overlay.showCard(Prompt(
            symbol: "scope",
            tint: Theme.color(for: .focus), colors: Theme.gradient(for: .focus),
            eyebrow: "Focus · \(engine.timeString) left",
            title: "You're in \(name)",
            detail: intention.isEmpty ? "Is this part of the block?" : "Working on: \(intention)",
            intention: nil,
            primary: PromptAction(title: "Back to it") { [weak self] in
                self?.overlay.dismiss(restoreFocus: false)
                self?.distractions.leave(app)
            },
            secondary: PromptAction(title: "This is work") { [weak self] in
                self?.distractions.allow(app)
                self?.overlay.dismiss()
            },
            links: [PromptAction(title: "Pause timer") { [weak self] in
                self?.engine.pause()
                self?.overlay.dismiss()
            }],
            escape: { [weak self] in
                self?.distractions.snooze(app)
                self?.overlay.dismiss()
            }
        ), kind: .distraction)
    }

    private func intentionBinding() -> Binding<String> {
        Binding(get: { [weak self] in self?.engine.intention ?? "" },
                set: { [weak self] in self?.engine.intention = $0 })
    }

    private static func minutesText(_ t: TimeInterval) -> String {
        let m = max(1, Int((t / 60).rounded()))
        return m == 1 ? "1 minute" : "\(m) minutes"
    }

    private func play(_ name: String) {
        guard settings.soundOn else { return }
        NSSound(named: NSSound.Name(name))?.play()
    }
}
