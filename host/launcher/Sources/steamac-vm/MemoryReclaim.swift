import Darwin
import Foundation
import QuartzCore

/// VM process: ask SteamOS to drop its clean page cache and compact memory (`reclaim-memory <id>`
/// → `reclaim-memory-ok|failed <id> …`; guest/progress-agent/src/compact.rs), so free page
/// reporting gives whole 2 MiB blocks back to macOS instead of the Mac compressing and swapping
/// RAM that only holds cached files. Asked while no game runs and SteamOS is ready:
/// - immediately under macOS memory pressure (warning or critical);
/// - `afterGame` seconds after the last game quits when the Mac is under pressure, holding a
///   large compressed pool (>= 2 GiB), is very low on available memory (<= 50%), or SteamOS
///   still holds a large page cache (>= 1 GiB);
/// - periodically while idle (every 30 s to check, with the same cooldown) when SteamOS's own
///   page cache (Steam, shader/asset reads) has grown to >= 1 GiB.
/// A game's assets and Steam's startup reads stay cached otherwise; reclaiming an idle cache
/// avoids keeping a large VM footprint that macOS would compress or swap. At most one request
/// per `cooldown`; one that falls inside it is retried when the cooldown ends, if the conditions
/// still hold. A level reported before SteamOS's agent could answer is read again when its
/// first heartbeat arrives (the Mac may already be short of memory at launch). Main thread only.
final class MemoryReclaim {
    static let afterGame: TimeInterval = 15
    static let cooldown: TimeInterval = 120
    static let timeout: TimeInterval = 150
    /// How often an idle session's page cache is checked while SteamOS is ready.
    static let idleInterval: TimeInterval = 30
    static let cacheThresholdMiB = 1024
    /// Host compressed memory at which a reclaim is worthwhile even at normal pressure.
    static let compressedThreshold: UInt64 = 2 << 30
    /// Host available memory percent at or below which a reclaim is worthwhile.
    static let availableThreshold = 50

    private let send: (String) -> Bool
    private let currentPressure: () -> String
    private let currentSnapshot: () -> HostMemory.Snapshot
    /// SteamOS is actually running (progress phase .running): don't drop cache during boot.
    private let canReclaim: () -> Bool
    private var guestCachedMiB: Int?
    private var lastIdleCheck: CFTimeInterval = 0
    /// --no-memory-reclaim: only the control FIFO asks (no game-exit or pressure reclaims).
    private let automatic: Bool
    private var lastAlive: CFTimeInterval = -.infinity
    private var lastProbe: CFTimeInterval = -.infinity
    private var lastPolicy: CFTimeInterval = -.infinity
    private var pressure = "normal"
    private var lastRequest: CFTimeInterval = -.infinity
    private var pending: (id: String, reason: String, footprint: UInt64?)?
    /// Games with a live scope (`game-start` … `game-exit`).
    private var games = Set<Int>()
    private var afterGameWork: DispatchWorkItem?
    private var retryWork: DispatchWorkItem?
    private var source: DispatchSourceMemoryPressure?
    /// Delays (seconds, work) instead of the main queue; the self-check runs them by hand.
    private let schedule: (TimeInterval, DispatchWorkItem) -> Void
    private let now: () -> CFTimeInterval

    convenience init(port: ProgressPort, automatic: Bool, canReclaim: @escaping () -> Bool) {
        self.init(send: { port.send($0) }, currentPressure: { HostMemory.pressureLevel() },
                  currentSnapshot: { HostMemory.current() }, canReclaim: canReclaim,
                  automatic: automatic)
    }

    init(send: @escaping (String) -> Bool, currentPressure: @escaping () -> String,
         currentSnapshot: (() -> HostMemory.Snapshot)? = nil,
         canReclaim: @escaping () -> Bool = { true }, automatic: Bool = true,
         now: @escaping () -> CFTimeInterval = { CACurrentMediaTime() },
         schedule: @escaping (TimeInterval, DispatchWorkItem) -> Void = {
             DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
         }) {
        self.send = send
        self.currentPressure = currentPressure
        self.currentSnapshot = currentSnapshot ?? {
            HostMemory.Snapshot(pressure: currentPressure(), availablePercent: nil, summary: "",
                                swapUsed: nil, swapTotal: nil, compressedBytes: nil)
        }
        self.canReclaim = canReclaim
        self.automatic = automatic
        self.now = now
        self.schedule = schedule
        self.lastIdleCheck = now()
    }

    /// --no-memory-reclaim disables dropping pages, not compiler throttling.
    func start() {
        if !automatic { log("memory: SteamOS page cache reclaim off (--no-memory-reclaim)") }
        let s = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        s.setEventHandler { [weak self, weak s] in
            guard let e = s?.data else { return }
            self?.hostPressure(e.contains(.critical) ? "critical" : e.contains(.warning) ? "warning" : "normal")
        }
        s.resume()
        source = s
        hostPressure(currentPressure())
    }

    private var agentRunning: Bool { now() - lastAlive < 10 }
    private static func underPressure(_ level: String) -> Bool { level == "warning" || level == "critical" }

    /// Why a snapshot warrants reclaiming idle SteamOS page cache, or nil when keeping it is free.
    static func reclaimReason(_ s: HostMemory.Snapshot) -> String? {
        if underPressure(s.pressure) { return "host memory pressure \(s.pressure)" }
        if let compressed = s.compressedBytes, compressed >= compressedThreshold {
            return "host memory compressed \(compressed >> 20) MiB"
        }
        if let available = s.availablePercent, available <= availableThreshold {
            return "host memory available \(available)%"
        }
        return nil
    }

    /// A reclaim reason from the host snapshot or from SteamOS's own page cache.
    private func reclaimCause() -> String? {
        if let reason = Self.reclaimReason(currentSnapshot()) { return reason }
        if let cached = guestCachedMiB, cached >= Self.cacheThresholdMiB {
            return "SteamOS page cache \(cached) MiB"
        }
        return nil
    }

    static func cachedMiB(inMemoryStats line: String) -> Int? {
        line.split(separator: " ").first { $0.hasPrefix("cached=") }
            .flatMap { Int($0.dropFirst("cached=".count)) }
    }

    /// Heartbeat-driven idle check: no game, SteamOS ready, and a large page cache to drop.
    private func idleCheck() {
        let t = now()
        guard canReclaim() else {
            lastIdleCheck = t   // count the idle grace period from SteamOS becoming ready
            return
        }
        guard automatic, games.isEmpty, afterGameWork == nil else { return }
        guard t - lastIdleCheck >= Self.idleInterval else { return }
        lastIdleCheck = t
        guard agentRunning, let cached = guestCachedMiB, cached >= Self.cacheThresholdMiB else { return }
        let reason = Self.reclaimReason(currentSnapshot()) ?? "SteamOS page cache \(cached) MiB"
        request("idle, \(reason)")
    }

    /// Let BootProgress see the port-open marker and heartbeats too.
    func handle(_ line: String) -> Bool {
        if line == "cursor-ready" {
            lastAlive = -.infinity
            return false
        }
        if line.hasPrefix("alive ") {
            let reconnect = !agentRunning
            lastAlive = now()
            // Dispatch pressure notifications can lag the kernel level by minutes.
            // Reconcile on existing heartbeats, without another timer or a cache
            // drop per beat. Refresh the guest's short-lived pause while needed.
            if reconnect || lastAlive - lastProbe >= 5 {
                lastProbe = lastAlive
                let level = currentPressure()
                if reconnect || level != pressure {
                    hostPressure(level, reconnect: reconnect)
                } else if Self.underPressure(pressure), lastAlive - lastPolicy >= 10 {
                    syncCompilers()
                }
            }
            if automatic { idleCheck() }
            return false
        }
        if line.hasPrefix("memory-stats ") {
            if let cached = Self.cachedMiB(inMemoryStats: line) { guestCachedMiB = cached }
            VMMemoryDiagnostics.shared.guestMemory(line)
            return true
        }
        guard line.hasPrefix("reclaim-memory-") else { return false }
        let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2, let p = pending, p.id == parts[1] else { return true }
        pending = nil
        let rest = parts.count > 2 ? parts[2] : ""
        if parts[0] == "reclaim-memory-ok" {
            // Free page reporting waits for ~2 s of quiet in the guest: read the footprint after it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                log("memory: reclaim \(p.id) (\(p.reason)): SteamOS \(rest); launcher footprint "
                    + "\(Self.mib(p.footprint)) → \(Self.mib(SuspendController.footprint()))")
            }
        } else {
            log("memory: reclaim \(p.id) (\(p.reason)) failed in SteamOS: \(rest)")
        }
        return true
    }

    func gameEvent(_ e: GuestGameEvent) {
        guard automatic else { return }
        switch e {
        case .start(let id):
            games.insert(id)
            afterGameWork?.cancel()
            afterGameWork = nil
            retryWork?.cancel()
            retryWork = nil
        case .exit(let id):
            guard games.remove(id) != nil, games.isEmpty else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.games.isEmpty else { return }
                self.afterGameWork = nil
                guard let reason = self.reclaimCause() else { return }
                self.request("last game quit, \(reason)")
            }
            afterGameWork = work
            schedule(Self.afterGame, work)
        default:
            break
        }
    }

    private func syncCompilers() {
        // The driver can be loaded after an initial warning, or not at all.
        ShaderCompileMonitor.setPressure(pressure)
        if agentRunning, send("memory-pressure \(pressure)") { lastPolicy = now() }
    }

    func hostPressure(_ level: String, reconnect: Bool = false) {
        guard level == "normal" || Self.underPressure(level) else { return }
        if pressure != level || reconnect {
            lastProbe = now()
            pressure = level
            syncCompilers()
            log("memory: pressure \(level), \(ShaderCompileMonitor.compileMemory() ?? "no compile pool")")
        }
        // A heartbeat or escalation during the post-game grace period must
        // throttle compilation immediately without dropping the cache early.
        guard automatic, Self.underPressure(level), games.isEmpty, afterGameWork == nil else { return }
        request("host memory pressure \(level)")
    }

    func request(_ reason: String, force: Bool = false) {
        let now = now()
        guard pending == nil, agentRunning else { return }
        guard force || now - lastRequest >= Self.cooldown else {
            // Inside the cooldown: ask once it ends if no game runs and the Mac is still short of memory.
            guard retryWork == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.retryWork = nil
                guard self.automatic, self.games.isEmpty,
                      let why = self.reclaimCause() else { return }
                self.request("\(why), retried after the cooldown")
            }
            retryWork = work
            schedule(lastRequest + Self.cooldown - now, work)
            return
        }
        let id = String(format: "%08x", arc4random())
        guard send("reclaim-memory \(id)") else { return }
        lastRequest = now
        let footprint = SuspendController.footprint()
        pending = (id, reason, footprint)
        log("memory: asked SteamOS to reclaim memory (request \(id), \(reason), launcher footprint \(Self.mib(footprint)))")
        schedule(Self.timeout, DispatchWorkItem { [weak self] in
            guard let self, self.pending?.id == id else { return }
            self.pending = nil
            log("memory: reclaim \(id): no answer from SteamOS")
        })
    }

    /// Control FIFO `reclaim-memory`: ask now (no cooldown).
    func control() { request("control", force: true) }

    /// A game exit at normal pressure sends nothing; under pressure it does. A request inside the
    /// cooldown is retried when it ends if the Mac is still under pressure, even if a game starts
    /// and quits in the meantime.
    private static func timingCheck() -> [String] {
        var failures: [String] = []
        var clock: CFTimeInterval = 1000
        var level = "normal"
        var sent: [String] = []
        var queued: [(at: CFTimeInterval, work: DispatchWorkItem)] = []
        let r = MemoryReclaim(send: { if $0.hasPrefix("reclaim-memory ") { sent.append($0) }; return true },
                              currentPressure: { level }, now: { clock },
                              schedule: { queued.append((clock + $0, $1)) })
        // Heartbeats every 5 s keep the agent up; due work runs in order.
        func advance(to t: CFTimeInterval) {
            while clock < t {
                clock = min(t, clock + 5)
                _ = r.handle("alive 1")
                while let i = queued.indices.filter({ queued[$0].at <= clock })
                        .min(by: { queued[$0].at < queued[$1].at }) {
                    let item = queued.remove(at: i)
                    if !item.work.isCancelled { item.work.perform() }
                }
            }
        }
        func answer() { if let id = sent.last?.split(separator: " ").last { _ = r.handle("reclaim-memory-ok \(id) test") } }
        _ = r.handle("alive 1")
        r.gameEvent(.start(appid: 570))
        r.gameEvent(.exit(appid: 570))
        advance(to: clock + afterGame + 1)
        if !sent.isEmpty { failures.append("memory reclaim: game exit at normal pressure sent \(sent)") }
        level = "warning"
        r.gameEvent(.start(appid: 570))
        advance(to: clock + 5)
        r.gameEvent(.exit(appid: 570))
        let reclaimAt = clock + afterGame
        level = "critical"
        advance(to: reclaimAt - 1)
        if !sent.isEmpty { failures.append("memory reclaim: dropped a running game's cache or skipped the exit delay") }
        advance(to: reclaimAt)
        if sent.count != 1 { failures.append("memory reclaim: game exit under pressure sent \(sent)") }
        answer()
        r.hostPressure("critical")
        // Starting a game cancels the queued retry. The next pressured game exit falls within
        // the same cooldown and must be able to schedule a new retry for its end.
        r.gameEvent(.start(appid: 570))
        advance(to: clock + 5)
        r.gameEvent(.exit(appid: 570))
        advance(to: reclaimAt + cooldown - 1)
        if sent.count != 1 { failures.append("memory reclaim: sent within the cooldown: \(sent)") }
        advance(to: reclaimAt + cooldown)
        if sent.count != 2 { failures.append("memory reclaim: request after a game canceled the first retry was not retried: \(sent)") }
        answer()
        r.hostPressure("warning")
        level = "normal"
        advance(to: clock + cooldown)
        if sent.count != 2 { failures.append("memory reclaim: retried after the pressure went back to normal: \(sent)") }
        return failures
    }

    private static func mib(_ bytes: UInt64?) -> String { bytes.map { "\($0 >> 20) MiB" } ?? "?" }

    /// No Dispatch notification: a warning discovered by a regular heartbeat
    /// must reach both consumers, and an agent restart must not lose the pause.
    private static func missedNotificationCheck() -> [String] {
        var clock: CFTimeInterval = 100
        var level = "normal"
        var commands: [String] = []
        let r = MemoryReclaim(send: { commands.append($0); return true }, currentPressure: { level },
                              now: { clock }, schedule: { _, _ in })
        func beat(_ seconds: Double) { clock += seconds; _ = r.handle("alive 1") }
        beat(0)
        level = "warning"
        beat(5)
        let reclaimed = commands.filter { $0.hasPrefix("reclaim-memory ") }
        guard reclaimed.count == 1, commands.contains("memory-pressure warning") else {
            return ["memory: missed a warning between heartbeats"]
        }
        commands.removeAll()
        beat(5)
        beat(5)
        _ = r.handle("cursor-ready")
        beat(1)
        level = "normal"
        beat(5)
        guard commands == ["memory-pressure warning", "memory-pressure warning", "memory-pressure normal"] else {
            return ["memory: pause refresh, reconnect or recovery failed: \(commands)"]
        }
        return []
    }

    /// Post-game reclaim at normal pressure when the host compressor or low available memory
    /// says the cached guest pages are costing the Mac RAM.
    private static func thresholdCheck() -> [String] {
        var failures: [String] = []
        var clock: CFTimeInterval = 0
        var compressed: UInt64 = 0
        var available = 70
        var sent: [String] = []
        var queued: [(at: CFTimeInterval, work: DispatchWorkItem)] = []
        let r = MemoryReclaim(send: { if $0.hasPrefix("reclaim-memory ") { sent.append($0) }; return true },
                              currentPressure: { "normal" },
                              currentSnapshot: {
                                  HostMemory.Snapshot(pressure: "normal", availablePercent: available, summary: "",
                                                      swapUsed: nil, swapTotal: nil, compressedBytes: compressed)
                              },
                              now: { clock }, schedule: { queued.append((clock + $0, $1)) })
        func advance(to t: CFTimeInterval) {
            while clock < t {
                clock = min(t, clock + 5)
                _ = r.handle("alive 1")
                while let i = queued.indices.filter({ queued[$0].at <= clock })
                        .min(by: { queued[$0].at < queued[$1].at }) {
                    let item = queued.remove(at: i)
                    if !item.work.isCancelled { item.work.perform() }
                }
            }
        }
        _ = r.handle("alive 1")
        r.gameEvent(.start(appid: 570))
        advance(to: 5)
        r.gameEvent(.exit(appid: 570))
        advance(to: 20)
        if !sent.isEmpty { failures.append("memory reclaim: post-game at normal pressure and low compression sent \(sent)") }
        compressed = 3 << 30
        r.gameEvent(.start(appid: 570))
        advance(to: 25)
        r.gameEvent(.exit(appid: 570))
        advance(to: 40)
        if sent.count != 1 { failures.append("memory reclaim: post-game compressed pool did not trigger: \(sent)") }
        if let id = sent.last?.split(separator: " ").last { _ = r.handle("reclaim-memory-ok \(id) test") }
        compressed = 0
        available = 45
        r.gameEvent(.start(appid: 570))
        advance(to: 45)
        r.gameEvent(.exit(appid: 570))
        advance(to: 160)   // inside the 120 s cooldown until then; the retry fires at its end
        if sent.count != 2 { failures.append("memory reclaim: post-game low available memory did not trigger: \(sent)") }
        return failures
    }

    /// Idle SteamOS with a large page cache is reclaimed once ready, even at normal host
    /// pressure, and not repeatedly once the cache is small.
    private static func idleCheckTest() -> [String] {
        var failures: [String] = []
        var clock: CFTimeInterval = 1000
        var ready = false
        var sent: [String] = []
        var queued: [(at: CFTimeInterval, work: DispatchWorkItem)] = []
        let r = MemoryReclaim(send: { if $0.hasPrefix("reclaim-memory ") { sent.append($0) }; return true },
                              currentPressure: { "normal" },
                              currentSnapshot: {
                                  HostMemory.Snapshot(pressure: "normal", availablePercent: 70, summary: "",
                                                      swapUsed: nil, swapTotal: nil, compressedBytes: 0)
                              },
                              canReclaim: { ready }, now: { clock },
                              schedule: { queued.append((clock + $0, $1)) })
        func advance(to t: CFTimeInterval) {
            while clock < t {
                clock = min(t, clock + 5)
                _ = r.handle("alive 1")
                while let i = queued.indices.filter({ queued[$0].at <= clock })
                        .min(by: { queued[$0].at < queued[$1].at }) {
                    let item = queued.remove(at: i)
                    if !item.work.isCancelled { item.work.perform() }
                }
            }
        }
        _ = r.handle("alive 1")
        _ = r.handle("memory-stats free=4000 available=6500 cached=1800 anon=700 swap=0 swap-total=0 stall=0")
        advance(to: 1040)
        if !sent.isEmpty { failures.append("idle reclaim: sent before SteamOS was ready: \(sent)") }
        ready = true
        advance(to: 1070)   // 30 s after becoming ready
        if sent.count != 1 { failures.append("idle reclaim: large idle cache not reclaimed: \(sent)") }
        if let id = sent.last?.split(separator: " ").last { _ = r.handle("reclaim-memory-ok \(id) test") }
        _ = r.handle("memory-stats free=6000 available=7000 cached=250 anon=700 swap=0 swap-total=0 stall=0")
        advance(to: 1300)
        if sent.count != 1 { failures.append("idle reclaim: reclaimed again with a small cache: \(sent)") }
        return failures
    }

    /// --selftest-settings: a warning before the first heartbeat reclaims once the agent is
    /// up; none while a game runs; at most one per cooldown.
    static func selfCheck() -> [String] {
        var sent: [String] = []
        var level = "warning"
        let r = MemoryReclaim(send: { if $0.hasPrefix("reclaim-memory ") { sent.append($0) }; return true },
                              currentPressure: { level }, schedule: { _, _ in })
        var failures = missedNotificationCheck()
        r.hostPressure("warning")
        if !sent.isEmpty { failures.append("memory reclaim: sent before the agent's first heartbeat: \(sent)") }
        _ = r.handle("alive 1")
        if sent.count != 1 || !sent[0].hasPrefix("reclaim-memory ") {
            failures.append("memory reclaim: startup warning not reclaimed at the first heartbeat: \(sent)")
        }
        // Answer it, then: a running game blocks pressure reclaims; the cooldown blocks repeats.
        if let id = sent.first?.split(separator: " ").last { _ = r.handle("reclaim-memory-ok \(id) test") }
        r.gameEvent(.start(appid: 570))
        r.hostPressure("critical")
        r.gameEvent(.exit(appid: 570))
        level = "normal"
        r.hostPressure("warning")
        if sent.count != 1 { failures.append("memory reclaim: sent during a game or within the cooldown: \(sent)") }
        failures += timingCheck()
        failures += thresholdCheck()
        failures += idleCheckTest()
        // Disabling cache drops must not disable the pressure policy for compilers.
        var offSent: [String] = []
        let off = MemoryReclaim(send: { offSent.append($0); return true }, currentPressure: { "critical" }, automatic: false,
                                schedule: { _, _ in })
        _ = off.handle("alive 1")
        off.hostPressure("warning")
        if offSent != ["memory-pressure critical", "memory-pressure warning"] {
            failures.append("memory reclaim: unexpected commands with --no-memory-reclaim: \(offSent)")
        }
        off.control()
        if offSent.last?.hasPrefix("reclaim-memory ") != true {
            failures.append("memory reclaim: control request not sent with --no-memory-reclaim: \(offSent)")
        }
        return failures
    }
}
