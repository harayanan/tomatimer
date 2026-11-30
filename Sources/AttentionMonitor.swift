import AppKit
import CoreGraphics
import Combine

/// Detects two ways of drifting off:
/// 1. Away: no keyboard/mouse input (or the Mac slept) for `awayMinutes` during a focus block.
///    Fires `onReturn` with the away duration once input resumes.
/// 2. Drift: in an active session, no timer running for `reminderMinutes`.
///    Fires `onDrift` every `reminderMinutes` until a timer starts or the session ends.
///    While nobody is at the Mac, reminders are held and one is shown on return.
///    After `sessionIdleLimit` with no input (or a sleep that long), `onSessionIdleEnd` fires.
@MainActor
final class AttentionMonitor: NSObject {
    private let engine: TimerEngine
    private let settings: Settings

    var onReturn: ((TimeInterval) -> Void)?
    var onDrift: (() -> Void)?
    var onDriftActiveChanged: ((Bool) -> Void)?
    /// Nobody has been at the Mac for an hour outside a running timer: end the session.
    var onSessionIdleEnd: (() -> Void)?

    static let sessionIdleLimit: TimeInterval = 60 * 60
    /// Input idle longer than this counts as "not at the Mac" for holding reminders.
    private let presenceIdle: TimeInterval = 90

    private var awaySince: Date?
    private var lastTick = Date()
    private var driftTimer: Timer?
    private var driftActive = false
    private var holdTimer: Timer?
    private var lastHoldPoll = Date()
    private var sleptAt: Date?
    private var cancellables = Set<AnyCancellable>()

    init(engine: TimerEngine, settings: Settings) {
        self.engine = engine
        self.settings = settings
        super.init()

        Publishers.CombineLatest(engine.$state, engine.$sessionActive)
            .removeDuplicates { $0 == $1 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluateDrift() }
            .store(in: &cancellables)

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    /// How long the user has been gone, as seen right now: input idle time or the gap since the
    /// last tick (sleep), whichever is longer. Used when a phase ends to tell if anyone saw it.
    func currentAwayDuration() -> TimeInterval {
        max(Self.secondsSinceLastInput(), Date().timeIntervalSince(lastTick))
    }

    @objc private func willSleep() { sleptAt = Date() }

    @objc private func didWake() {
        defer { sleptAt = nil }
        guard let slept = sleptAt, Date().timeIntervalSince(slept) >= Self.sessionIdleLimit else { return }
        // A running timer resolves itself on its next tick (the phase-end path handles long absences).
        if engine.sessionActive && engine.state != .running { endForIdle() }
    }

    private func endForIdle() {
        stopHold()
        onSessionIdleEnd?()
    }

    // MARK: Away detection (called every second while a timer runs)

    func tick() {
        let now = Date()
        let gap = now.timeIntervalSince(lastTick)
        lastTick = now

        guard engine.state == .running, engine.phase == .focus else {
            awaySince = nil
            return
        }

        let threshold = TimeInterval(settings.awayMinutes * 60)
        let idle = Self.secondsSinceLastInput()

        // A long gap between ticks means the Mac slept.
        if gap > threshold, awaySince == nil {
            awaySince = now.addingTimeInterval(-gap)
        }
        if idle >= threshold, awaySince == nil {
            awaySince = now.addingTimeInterval(-idle)
        }
        if let since = awaySince, idle < 3 {
            awaySince = nil
            let away = now.timeIntervalSince(since) - idle
            if away >= threshold { onReturn?(away) }
        }
    }

    static func secondsSinceLastInput() -> TimeInterval {
        // ~0 is kCGAnyInputEventType: any keyboard, mouse or trackpad event.
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    // MARK: Drift reminders

    /// Restart the reminder countdown (e.g. after "Remind me later").
    func snooze() {
        guard driftTimer != nil else { return }
        stopHold()
        scheduleDrift()
    }

    private func evaluateDrift() {
        let shouldWatch = engine.sessionActive && engine.state != .running
        if shouldWatch {
            if driftTimer == nil { scheduleDrift() }
        } else {
            driftTimer?.invalidate()
            driftTimer = nil
            stopHold()
            setDriftActive(false)
        }
        if engine.state == .running { lastTick = Date() }
    }

    private func scheduleDrift() {
        driftTimer?.invalidate()
        let interval = TimeInterval(max(1, settings.reminderMinutes) * 60)
        let t = Timer(timeInterval: interval, target: self, selector: #selector(driftFired), userInfo: nil, repeats: true)
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        driftTimer = t
    }

    @objc private func driftFired() {
        guard engine.sessionActive, engine.state != .running else { return }
        let idle = Self.secondsSinceLastInput()
        if idle >= Self.sessionIdleLimit { endForIdle(); return }
        if idle >= presenceIdle {
            // Nobody at the Mac: hold the reminder and show it when they come back.
            startHold()
            return
        }
        remind()
    }

    private func remind() {
        setDriftActive(true)
        onDrift?()
    }

    private func startHold() {
        guard holdTimer == nil else { return }
        lastHoldPoll = Date()
        let t = Timer(timeInterval: 5, target: self, selector: #selector(holdPoll), userInfo: nil, repeats: true)
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        holdTimer = t
    }

    private func stopHold() {
        holdTimer?.invalidate()
        holdTimer = nil
    }

    @objc private func holdPoll() {
        let now = Date()
        let gap = now.timeIntervalSince(lastHoldPoll)
        lastHoldPoll = now
        guard engine.sessionActive, engine.state != .running else { stopHold(); return }
        let idle = Self.secondsSinceLastInput()
        if idle >= Self.sessionIdleLimit || gap >= Self.sessionIdleLimit { endForIdle(); return }
        if idle < 3 {
            stopHold()
            remind()
            scheduleDrift()   // next reminder counts from the return
        }
    }

    private func setDriftActive(_ on: Bool) {
        guard on != driftActive else { return }
        driftActive = on
        onDriftActiveChanged?(on)
    }
}
