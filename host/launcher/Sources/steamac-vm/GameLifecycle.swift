import AppKit
import Foundation
import QuartzCore

/// Game lifecycle from the guest agent (`game-start` / `game-exit`, games.rs) and focus lines.
/// Tracks the running game for the launcher's notices (closed-by-itself card, low-memory warning)
/// and for the background game pause. Game statistics are not collected.
final class GameSessionTracker {
    enum End: String {
        case exit, shutdown, session, replaced
    }

    private struct Live {
        let appid: Int
        let started = Date()
        /// Opened by `game-start` (else by the first focus).
        var fromGameStart: Bool
        var firstWindow: Date?
        var playS = 0.0
    }

    private let options: Options
    private var live: [Int: Live] = [:]
    private var focused: Int?
    private var frozen: Int?
    /// The game play time is counted for, and since when (CACurrentMediaTime).
    private var activeGame: Int?
    private var activeSince: CFTimeInterval = 0
    /// The whole VM is paused (suspend, guest sleep).
    var vmPaused = false { didSet { if vmPaused != oldValue { updateActivity() } } }
    /// A game's first scope appeared (`game-start`): its app id.
    var onGameStart: ((Int) -> Void)?
    /// A game's session ended: its app id, title, seconds played, whether a window appeared and how it ended.
    var onGameEnd: ((Int, String, Int, Bool, End) -> Void)?

    init(options: Options, progress: BootProgress) {
        self.options = options
        let previousFocus = progress.onFocus
        progress.onFocus = { [weak self] f in previousFocus?(f); self?.focus(f) }
        let previousEvent = progress.onGameEvent
        progress.onGameEvent = { [weak self] e in previousEvent?(e); self?.event(e) }
        let previousShutdown = progress.onShutdown
        progress.onShutdown = { [weak self] reboot in previousShutdown?(reboot); self?.endAll(.shutdown) }
    }

    /// GamePause: the game the guest confirmed frozen (nil = running).
    func gamePaused(_ appid: Int?) {
        frozen = appid
        updateActivity()
    }

    private func focus(_ f: GuestFocus) {
        switch f {
        case .game(let id) where GameSessionTracker.isSteamApp(id):
            // An agent without lifecycle lines: a game focused after another one replaced it.
            if let previous = focused, previous != id, live[previous]?.fromGameStart == false {
                end(previous, .replaced)
            }
            if live[id] == nil { begin(id, fromGameStart: false) }
            if live[id]?.firstWindow == nil { live[id]?.firstWindow = Date() }
            focused = id
        case .sessionEnded:
            focused = nil
            endAll(.session)
        default:
            focused = nil
        }
        updateActivity()
    }

    /// Steam app ids. Non-Steam shortcuts added to the library get ids with the top bit set,
    /// meaningful only on this Mac: they are not tracked.
    static func isSteamApp(_ id: Int) -> Bool { id > 0 && id <= Int(Int32.max) }

    private func event(_ e: GuestGameEvent) {
        guard GameSessionTracker.isSteamApp(e.appid) else { return }
        switch e {
        case .start(let id):
            if live[id] == nil {
                begin(id, fromGameStart: true)
            } else {
                live[id]?.fromGameStart = true
            }
        case .exit(let id):
            end(id, .exit)
        case .memory, .proton, .gfx:
            break
        }
    }

    private func updateActivity() {
        let now = CACurrentMediaTime()
        let want = focused.flatMap { id in id != frozen && !vmPaused && live[id] != nil ? id : nil }
        if let id = activeGame, live[id] != nil {
            live[id]?.playS += now - activeSince
        }
        activeGame = want
        activeSince = now
    }

    private func endAll(_ how: End) {
        for id in live.keys.sorted() { end(id, how) }
    }

    private func end(_ id: Int, _ how: End) {
        // Close the counting period first (activeGame == id only while it is focused).
        if focused == id { focused = nil }
        updateActivity()
        guard let s = live.removeValue(forKey: id) else { return }
        let playS = Int(s.playS.rounded())
        let window = s.firstWindow != nil ? "yes" : "no"
        log("game: \(id) ended (\(how.rawValue)): ran \(max(0, Int(Date().timeIntervalSince(s.started).rounded()))) s, played \(playS) s, window \(window)")
        onGameEnd?(id, title(of: id), playS, s.firstWindow != nil, how)
    }

    /// A new session, created by `game-start` or by the game's first focus (the focus can come
    /// first): onGameStart hears of it once, whichever path created it.
    private func begin(_ id: Int, fromGameStart: Bool) {
        live[id] = Live(appid: id, fromGameStart: fromGameStart)
        log("game: \(id) started\(fromGameStart ? "" : " (first focus)")")
        onGameStart?(id)
    }

    /// From the Mac a crash and a quit look the same, so the "did it close by itself?" card is
    /// offered only when a crash is likely: a short session (under 10 minutes of play) or an exit
    /// while macOS is under memory pressure. A normal evening of play ends without it.
    static func offersReportAfterExit(playS: Int, hostPressure: String) -> Bool {
        playS < 600 || hostPressure == "warning" || hostPressure == "critical"
    }

    /// --selftest-settings: onGameStart fires once per session whether the focus or `game-start`
    /// comes first, and not again for either of them later in the session.
    static func selfCheck() -> [String] {
        var failures: [String] = []
        if !offersReportAfterExit(playS: 120, hostPressure: "normal")
            || offersReportAfterExit(playS: 3600, hostPressure: "normal")
            || !offersReportAfterExit(playS: 3600, hostPressure: "warning")
            || !offersReportAfterExit(playS: 3600, hostPressure: "critical") {
            failures.append("game exit report card: short sessions or memory pressure only")
        }
        return failures + sessionStartCheck()
    }

    private static func sessionStartCheck() -> [String] {
        let progress = BootProgress()
        let tracker = GameSessionTracker(options: Options(), progress: progress)
        var starts: [Int] = []
        tracker.onGameStart = { starts.append($0) }
        progress.onFocus?(.game(570))
        progress.onGameEvent?(.start(appid: 570))
        progress.onGameEvent?(.start(appid: 730))
        progress.onFocus?(.game(730))
        progress.onFocus?(.game(570))
        progress.onGameEvent?(.start(appid: 730))
        progress.onFocus?(.steam)
        return starts == [570, 730] ? [] : ["game lifecycle: onGameStart \(starts), expected [570, 730] (focus first, start first, repeats)"]
    }

    /// The game's name as recorded by Settings, else "App <id>".
    func title(of id: Int) -> String {
        LauncherSettings.shared.gameName(id) ?? String(localized: "App \(String(id))", comment: "Game without a known name; Steam app ID")
    }
}
