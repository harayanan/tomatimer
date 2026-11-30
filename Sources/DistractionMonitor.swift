import AppKit
import Combine

/// Watches which app is in front during a running focus block. When an app on the user's
/// distracting list stays in front for `grace` seconds, fires `onNudge`.
/// Uses NSWorkspace activation notifications only, so it needs no permission.
/// App blocking can later plug in here (e.g. hide the app instead of nudging).
@MainActor
final class DistractionMonitor: NSObject {
    private let engine: TimerEngine
    private let settings: Settings

    var onNudge: ((NSRunningApplication) -> Void)?

    /// Seconds a distracting app may stay in front before the nudge (a quick glance is fine).
    private let grace: TimeInterval = 10
    /// After the nudge is dismissed with Esc, ask again if still there after this long.
    private let snoozeInterval: TimeInterval = 120

    private var pending: Timer?
    private var pendingBundle: String?
    /// Apps the user said are work, for the current focus block.
    private var allowedThisBlock = Set<String>()
    /// The most recent app in front that is not distracting and not Tomatimer.
    private(set) weak var lastWorkApp: NSRunningApplication?
    private var cancellables = Set<AnyCancellable>()

    init(engine: TimerEngine, settings: Settings) {
        self.engine = engine
        self.settings = settings
        super.init()

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil
        )

        // A new focus block clears the "this is work" list; any state change re-evaluates.
        engine.$phase
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.allowedThisBlock.removeAll() }
            .store(in: &cancellables)
        engine.$state
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluate(NSWorkspace.shared.frontmostApplication) }
            .store(in: &cancellables)
    }

    nonisolated static func isSelf(_ app: NSRunningApplication?) -> Bool {
        app?.bundleIdentifier == Bundle.main.bundleIdentifier || app?.processIdentifier == ProcessInfo.processInfo.processIdentifier
    }

    func isDistracting(_ app: NSRunningApplication?) -> Bool {
        guard let id = app?.bundleIdentifier else { return false }
        return settings.distractingApps.contains(id)
    }

    /// "This is work": stop nudging about this app until the block ends.
    func allow(_ app: NSRunningApplication) {
        if let id = app.bundleIdentifier { allowedThisBlock.insert(id) }
        cancel()
    }

    /// Esc on the nudge: ask again later if the app is still in front.
    func snooze(_ app: NSRunningApplication) {
        schedule(for: app, after: snoozeInterval)
    }

    /// "Back to it": hide the distracting app and bring back the last work app.
    func leave(_ app: NSRunningApplication) {
        cancel()
        app.hide()
        if let work = lastWorkApp, !work.isTerminated {
            work.activate(options: [])
        }
    }

    // MARK: Internals

    @objc private func appActivated(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if let app, !Self.isSelf(app), !isDistracting(app), app.activationPolicy == .regular {
            lastWorkApp = app
        }
        // Tomatimer itself coming forward (panel, prompts) keeps any pending check as is.
        if Self.isSelf(app) { return }
        evaluate(app)
    }

    private func evaluate(_ app: NSRunningApplication?) {
        guard settings.nudgeDistractions,
              engine.state == .running, engine.phase == .focus,
              let app, let id = app.bundleIdentifier,
              isDistracting(app), !allowedThisBlock.contains(id) else {
            if !Self.isSelf(app) { cancel() }
            return
        }
        if pendingBundle == id, pending != nil { return }
        schedule(for: app, after: grace)
    }

    private func schedule(for app: NSRunningApplication, after delay: TimeInterval) {
        cancel()
        pendingBundle = app.bundleIdentifier
        let t = Timer(timeInterval: delay, target: self, selector: #selector(fire), userInfo: nil, repeats: false)
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        pending = t
    }

    private func cancel() {
        pending?.invalidate()
        pending = nil
        pendingBundle = nil
    }

    @objc private func fire() {
        let expected = pendingBundle
        cancel()
        guard settings.nudgeDistractions, engine.state == .running, engine.phase == .focus,
              let front = NSWorkspace.shared.frontmostApplication,
              let id = front.bundleIdentifier, id == expected,
              isDistracting(front), !allowedThisBlock.contains(id) else { return }
        onNudge?(front)
    }
}

/// Display helpers for the distracting-apps list in settings.
enum AppCatalog {
    struct Entry: Identifiable, Hashable {
        let id: String
        let name: String
    }

    /// Common distracting apps, offered in the "Add app" menu when installed.
    static let suggestions: [String] = [
        "com.tinyspeck.slackmacgap", "com.apple.MobileSMS", "net.whatsapp.WhatsApp", "desktop.WhatsApp",
        "ru.keepcoder.Telegram", "com.hnc.Discord", "com.apple.mail", "com.spotify.client",
        "com.apple.Music", "com.apple.TV", "com.apple.news", "com.apple.podcasts",
    ]

    private static let knownNames: [String: String] = [
        "com.tinyspeck.slackmacgap": "Slack", "com.apple.MobileSMS": "Messages",
        "net.whatsapp.WhatsApp": "WhatsApp", "desktop.WhatsApp": "WhatsApp",
        "ru.keepcoder.Telegram": "Telegram", "com.hnc.Discord": "Discord", "com.apple.mail": "Mail",
        "com.spotify.client": "Spotify", "com.apple.Music": "Music", "com.apple.TV": "TV",
        "com.apple.news": "News", "com.apple.podcasts": "Podcasts",
    ]

    static func url(for bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static func name(for bundleID: String) -> String {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let name = running.localizedName { return name }
        if let url = url(for: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return knownNames[bundleID] ?? bundleID.components(separatedBy: ".").last ?? bundleID
    }

    static func icon(for bundleID: String) -> NSImage? {
        guard let url = url(for: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Regular apps running now, for the "Add app" menu.
    static func runningApps(excluding: [String]) -> [Entry] {
        var seen = Set(excluding)
        var out: [Entry] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, !seen.contains(id), !DistractionMonitor.isSelf(app) else { continue }
            seen.insert(id)
            out.append(Entry(id: id, name: app.localizedName ?? name(for: id)))
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func installedSuggestions(excluding: [String]) -> [Entry] {
        suggestions.filter { !excluding.contains($0) && url(for: $0) != nil }.map { Entry(id: $0, name: name(for: $0)) }
    }
}
