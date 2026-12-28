import AppKit
import CryptoKit
import Darwin
import Foundation
import Metal
import SystemConfiguration

/// "Report a Problem" (Help menu, Settings > General, the stall card, the offer after an unexpected
/// VM exit): the user's description plus a bundle of logs is saved locally (ReportWindow.swift has
/// the dialog) so it can be attached to a GitHub issue by hand. Nothing is uploaded by the app.
/// This file: the per-session logs the bundle draws on, the guest log request and collection into
/// a report folder (~/Library/Logs/<domain>/reports/<date>-<id>/).

// MARK: - session logs

/// Per-session logs in the supervisor's run dir (/tmp/steamac-<pid>, removed when the launcher
/// exits): `launcher.log` = every stderr line of both processes (the supervisor's stderr tap:
/// launcher, libkrun, virglrenderer, KosmicKrisp), `console.log` = the hvc0 console (VM process).
/// Lines get the local time in front; a file over `limit` becomes `<name>.1`.

final class RollingLog: @unchecked Sendable {
    static let launcher = RollingLog(name: "launcher.log")
    static let console = RollingLog(name: "console.log")
    static let limit = 4 << 20

    let name: String
    private let lock = NSLock()
    private var dir: String?
    private var handle: FileHandle?
    private var size = 0

    init(name: String) { self.name = name }

    func open(dir: String) {
        lock.lock()
        defer { lock.unlock() }
        guard self.dir != dir else { return }
        try? handle?.close()
        handle = nil
        self.dir = dir
        let path = dir + "/" + name
        let fm = FileManager.default
        if let attrs = try? fm.attributesOfItem(atPath: path), let n = attrs[.size] as? Int, n > RollingLog.limit {
            let old = path + ".1"
            try? fm.removeItem(atPath: old)
            try? fm.moveItem(atPath: path, toPath: old)
        }
        fm.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
        handle = try? FileHandle(forWritingTo: URL(fileURLWithPath: path))
        _ = try? handle?.seekToEnd()
        size = (try? fm.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
    }

    func append(_ line: String) {
        let data = Data(line.utf8)
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        if size + data.count > RollingLog.limit {
            let path = (dir ?? "") + "/" + name
            try? handle.close()
            let old = path + ".1"
            try? FileManager.default.removeItem(atPath: old)
            try? FileManager.default.moveItem(atPath: path, toPath: old)
            FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
            self.handle = try? FileHandle(forWritingTo: URL(fileURLWithPath: path))
            size = 0
        }
        if let h = self.handle {
            _ = try? h.write(contentsOf: data)
            size += data.count
        }
    }

    static func tail(dir: String, name: String, maxBytes: Int) -> Data? {
        let path = dir + "/" + name
        guard let fh = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else { return nil }
        defer { try? fh.close() }
        let total = (try? fh.seekToEnd()) ?? 0
        let start = total > UInt64(maxBytes) ? total - UInt64(maxBytes) : 0
        _ = try? fh.seek(toOffset: start)
        return try? fh.readToEnd()
    }
}

// MARK: - guest logs

/// VM process: asks the guest agent for its log bundle over fx.progress (host writes
/// `collect-logs <id>`, the agent answers `logs-begin <id> <size>`, base64 `logs <id> <chunk>`
/// lines and `logs-end <id> <sha256>`, or `logs-failed <id> <reason>`; see
/// guest/progress-agent/src/collect.rs). Main thread only.
final class GuestLogs {
    private let port: ProgressPort
    private var lastAlive: CFTimeInterval = 0
    private var pending: (id: String, size: Int?, data: Data, done: (Result<Data, OptionError>) -> Void)?

    init(port: ProgressPort) { self.port = port }

    /// The agent's heartbeat arrived recently (it can answer a request).
    var agentRunning: Bool { lastAlive > 0 && CACurrentMediaTime() - lastAlive < 10 }

    /// One fx.progress line; true if it belonged to a log transfer (not for BootProgress).
    func handle(_ line: String) -> Bool {
        if line.hasPrefix("alive ") {
            lastAlive = CACurrentMediaTime()
            return false
        }
        guard line.hasPrefix("logs") else { return false }
        let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
        guard ["logs-begin", "logs", "logs-end", "logs-failed"].contains(parts[0]) else { return false }
        guard parts.count >= 2, var p = pending, p.id == parts[1] else { return true }   // stale or foreign transfer
        let rest = parts.count > 2 ? parts[2] : ""
        switch parts[0] {
        case "logs-begin":
            p.size = Int(rest)
            p.data.reserveCapacity(p.size ?? 0)
            pending = p
        case "logs":
            guard let chunk = Data(base64Encoded: rest) else { finish(.failure(OptionError("corrupt chunk"))); return true }
            pending?.data.append(chunk)
        case "logs-end":
            let digest = SHA256.hash(data: p.data).map { String(format: "%02x", $0) }.joined()
            if p.size != p.data.count {
                finish(.failure(OptionError("incomplete bundle (\(p.data.count) of \(p.size.map(String.init) ?? "?") bytes)")))
            } else if digest != rest.trimmingCharacters(in: .whitespaces) {
                finish(.failure(OptionError("checksum mismatch")))
            } else {
                finish(.success(p.data))
            }
        default:
            finish(.failure(OptionError("guest agent: \(rest.isEmpty ? "failed" : rest)")))
        }
        return true
    }

    func request(timeout: TimeInterval, done: @escaping (Result<Data, OptionError>) -> Void) {
        if pending != nil { finish(.failure(OptionError("superseded"))) }
        let id = String(format: "%08x", arc4random())
        guard port.send("collect-logs \(id)") else {
            done(.failure(OptionError("cannot write to the fx.progress port")))
            return
        }
        log("report: asked the guest for its logs (request \(id))")
        pending = (id, nil, Data(), done)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self, self.pending?.id == id else { return }
            self.finish(.failure(OptionError("no answer from the guest within \(Int(timeout)) s")))
        }
    }

    private func finish(_ r: Result<Data, OptionError>) {
        guard let p = pending else { return }
        pending = nil
        switch r {
        case .success(let d): log("report: guest log bundle \(p.id): \(d.count) bytes, sha256 verified")
        case .failure(let e): log("report: guest log bundle \(p.id): \(e)")
        }
        p.done(r)
    }
}

// MARK: - collection

/// What the user chose to include (the dialog's checkboxes).
struct ReportChoices: Equatable {
    var launcherLogs = true
    var guestLogs = true
    var screenshot = false
}

/// Where the report is made: the VM process (window, running guest) or the supervisor after the
/// VM process ended (no guest, no window).
struct ReportContext {
    /// menu | settings | stall | game | crash | control
    var origin: String
    var options: Options?
    var runDir: String?
    var guest: GuestLogs?
    /// The VM window's picture (nil without a window).
    var captureScreenshot: ((@escaping (CGImage?) -> Void) -> Void)?
    /// Main-thread controller state and passive HID inventory, only with launcher logs.
    var controllerDiagnostics: (() -> String)?
    /// After an unexpected VM exit: what happened ("VM process crashed (SIGABRT)").
    var exitSummary: String?
}

/// One report folder: ~/Library/Logs/<domain>/reports/<yyyy-MM-dd-HHmmss>-<id>/.
final class ReportBundle: @unchecked Sendable {
    static var reportsDir: String {
        NSHomeDirectory() + "/Library/Logs/" + LauncherSettings.defaultDomain + "/reports"
    }
    static let logTail = 2 << 20
    static let guestTimeout: TimeInterval = 20

    /// Random id of this report (32 hex digits); the first 8 are the report ID shown.
    let eventId: String
    let dir: String
    let choices: ReportChoices
    let context: ReportContext
    private(set) var notes: [String] = []

    var shortId: String { String(eventId.prefix(8)) }

    private init(context: ReportContext, choices: ReportChoices) throws {
        eventId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        dir = ReportBundle.reportsDir + "/" + f.string(from: Date()) + "-" + String(eventId.prefix(8))
        self.choices = choices
        self.context = context
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    func delete() {
        try? FileManager.default.removeItem(atPath: dir)
    }

    /// Collect everything chosen (main actor: the screenshot and the guest request run there).
    @MainActor
    static func collect(context: ReportContext, choices: ReportChoices, status: (String) -> Void) async throws -> ReportBundle {
        let b = try ReportBundle(context: context, choices: choices)
        if choices.launcherLogs, let diagnostics = context.controllerDiagnostics {
            b.write("controllers.txt", ReportBundle.scrub(diagnostics()))
        }
        if choices.launcherLogs {
            let window = NSApp.windows.first { $0.contentView is VMView }
            b.write("game-mode.txt", GameModeDiagnostics.snapshot(window: window))
        }
        status(choices.launcherLogs ? String(localized: "Collecting launcher logs…") : String(localized: "Collecting system information…"))
        await Task.detached { b.writeHostFiles() }.value
        if choices.screenshot {
            if let capture = context.captureScreenshot {
                status(String(localized: "Taking a screenshot of the VM window…"))
                let image: CGImage? = await withCheckedContinuation { c in
                    var resumed = false
                    let once = { (img: CGImage?) in
                        guard !resumed else { return }
                        resumed = true
                        c.resume(returning: img)
                    }
                    capture { img in DispatchQueue.main.async { once(img) } }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { once(nil) }
                }
                if let image, (try? PNG.write(image, to: b.dir + "/screenshot.png")) != nil {
                    b.notes.append("screenshot: \(image.width)x\(image.height)")
                } else {
                    b.notes.append("screenshot: the VM window did not draw within 3 s; none included")
                }
            } else {
                b.notes.append("screenshot: no VM window")
            }
        }
        if choices.guestLogs {
            if let guest = context.guest, guest.agentRunning {
                status(String(localized: "Asking the guest for its logs (up to \(Int(guestTimeout)) s)…"))
                let r: Result<Data, OptionError> = await withCheckedContinuation { c in
                    guest.request(timeout: guestTimeout) { c.resume(returning: $0) }
                }
                switch r {
                case .success(let data):
                    do {
                        try data.write(to: URL(fileURLWithPath: b.dir + "/guest-logs.tar.gz"))
                        b.notes.append("guest logs: \(data.count) bytes from the guest agent")
                    } catch {
                        b.notes.append("guest logs: cannot save (\(error))")
                    }
                case .failure(let e):
                    b.notes.append("guest logs: not included (\(e))")
                }
            } else {
                b.notes.append("guest logs: not included (" + (context.guest == nil ? "the VM is not running"
                    : "the guest agent is not running or not responding") + ")")
            }
        }
        status(String(localized: "Collecting system information…"))
        await Task.detached { b.writeSystemInfo() }.value
        log("report: collected \(b.shortId) in \((b.dir as NSString).abbreviatingWithTildeInPath)")
        return b
    }

    // MARK: files

    private func write(_ name: String, _ text: String) {
        try? text.write(toFile: dir + "/" + name, atomically: true, encoding: .utf8)
    }

    private func writeHostFiles() {
        write("settings.txt", settingsDump())
        guard let runDir = context.runDir else {
            notes.append("launcher and console logs: no run directory (launcher started without its supervisor)")
            return
        }
        if choices.launcherLogs {
            write("game-policy.log", ReportBundle.scrub(GameModeDiagnostics.policyLog(in: dir)))
            if let data = RollingLog.tail(dir: runDir, name: "remote-play-status.txt", maxBytes: 16 << 10) {
                write("remote-play-status.txt", ReportBundle.scrub(String(decoding: data, as: UTF8.self)))
            }
            if FileManager.default.fileExists(atPath: runDir + "/api.sock") {
                write("gvproxy-forwards.txt", ReportBundle.scrub(Gvproxy.forwardingDiagnostics(runDir: runDir)))
            } else {
                notes.append("gvproxy forward API: no socket (network disabled or supervisor exited)")
            }
            if let data = RollingLog.tail(dir: runDir, name: "gvproxy.log", maxBytes: 64 << 10) {
                write("gvproxy.log", ReportBundle.scrub(String(decoding: data, as: UTF8.self)))
            }
            if let data = RollingLog.tail(dir: runDir, name: RollingLog.launcher.name, maxBytes: ReportBundle.logTail) {
                write("launcher.log", ReportBundle.scrub(String(decoding: data, as: UTF8.self)))
            } else {
                notes.append("launcher log: none recorded this session")
            }
            // Perf and stall lines of the whole session (the log above is only its tail).
            if let all = RollingLog.tail(dir: runDir, name: RollingLog.launcher.name, maxBytes: 8 * RollingLog.limit) {
                let lines = String(decoding: all, as: UTF8.self).split(separator: "\n")
                    .filter { $0.contains("] perf: ") || $0.contains("] stall: ") }
                if !lines.isEmpty { write("perf-stall.log", ReportBundle.scrub(lines.suffix(3000).joined(separator: "\n") + "\n")) }
            }
        }
        // The hvc0 console is the guest's: only with "Include guest logs".
        if choices.guestLogs {
            if let data = RollingLog.tail(dir: runDir, name: RollingLog.console.name, maxBytes: ReportBundle.logTail) {
                write("console.log", ReportBundle.scrub(String(decoding: data, as: UTF8.self)))
            } else {
                notes.append("guest console log: none recorded this session")
            }
        }
    }

    /// Saved preferences (never the SSH password: that lives in the Keychain and is not a
    /// preference; game names are left out), command-line overrides of this run.
    private func settingsDump() -> String {
        let s = LauncherSettings.shared
        var out = "# Saved settings (\(LauncherSettings.domain)); '-' = default\n"
        for key in LauncherSettings.Key.allCases where key != .gameNames {
            let v = s.defaults.object(forKey: key.rawValue).map { "\($0)" } ?? "-"
            out += "\(key.rawValue) = \(v)\n"
        }
        let perGame = s.defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("autoCapture.") }
        for (k, v) in perGame.sorted(by: { $0.key < $1.key }) { out += "\(k) = \(v)\n" }
        if !s.overrides.isEmpty {
            out += "\n# Overridden by the command line for this run\n"
            for (k, flag) in s.overrides.sorted(by: { $0.key.rawValue < $1.key.rawValue }) { out += "\(k.rawValue): \(flag)\n" }
        }
        return ReportBundle.scrub(out)
    }

    private func writeSystemInfo() {
        var lines: [String] = []
        func add(_ k: String, _ v: String?) { if let v, !v.isEmpty { lines.append("\(k): \(v)") } }
        let info = Bundle.main.infoDictionary ?? [:]
        let v = ProcessInfo.processInfo.operatingSystemVersion
        add("report", "\(eventId) (ID \(shortId))")
        add("created", ISO8601DateFormatter().string(from: Date()))
        add("origin", context.origin)
        add("app", "\(BuildInfo.releaseName) (\(BuildInfo.buildKind.rawValue)), version \(info["CFBundleShortVersionString"] as? String ?? "?")"
            + " build \(info["CFBundleVersion"] as? String ?? "?")")
        add("app path", Bundle.main.bundlePath)
        add("macOS", "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion) (\(ReportBundle.sysctl("kern.osversion") ?? "?"))")
        add("mac", "\(ReportBundle.sysctl("hw.model") ?? "?"), \(ReportBundle.sysctl("machdep.cpu.brand_string") ?? "?"), "
            + "\(ProcessInfo.processInfo.activeProcessorCount) cores, \(ProcessInfo.processInfo.physicalMemory >> 30) GB")
        add("gpu", MTLCreateSystemDefaultDevice()?.name ?? "none")
        for (label, lib) in [("libkrun", "libkrun.2.dylib"), ("virglrenderer", "libvirglrenderer.1.dylib"),
                             ("KosmicKrisp", "libvulkan_kosmickrisp.dylib")] {
            add(label, ReportBundle.libraryIdentity(lib))
        }
        add("KosmicKrisp patch", info["SteamacKosmicKrispRevision"] as? String)
        if let o = context.options {
            add("kernel", (ReportBundle.kernelVersion(image: o.kernel) ?? "?") + " (\(o.kernel))")
            add("initramfs", o.initrd)
            for (i, d) in o.disks.enumerated() { add("disk \(i)", ReportBundle.diskInfo(d.path) + (d.readOnly ? " (ro)" : "")) }
            add("vm", "cpus \(o.cpus) (\(o.cpusSource.rawValue)), memory \(o.memMiB) MiB (\(o.memSource.rawValue)), "
                + "display \(o.guestSize.0)x\(o.guestSize.1)@\(o.refreshRate)" + (o.pixelScale > 1 ? " retina \(o.pixelScale)x" : "")
                + (o.headless ? " headless" : o.fullscreen ? " fullscreen" : " windowed")
                + ", mouse \(o.mouseMode.rawValue), network \(o.network ? "on" : "off"), sound \(o.sound ? "on" : "off"), gamepad \(o.gamepad ? "on" : "off")"
                + ", vulkan \(o.vulkanDriver.rawValue), wmtr \(o.wmtrLibrary == nil ? "off" : "on")")
            add("cmdline", o.cmdline)
        }
        var build: String?, layer: String?
        if let dir = context.runDir,
           let console = RollingLog.tail(dir: dir, name: RollingLog.console.name, maxBytes: 8 * RollingLog.limit) {
            for line in String(decoding: console, as: UTF8.self).split(separator: "\n") {
                if build == nil, line.contains("steamac-init: rootfs-"), let r = line.range(of: "BUILD_ID=") {
                    build = String(line[r.upperBound...].prefix { !$0.isWhitespace })
                } else if layer == nil, let r = line.range(of: "steamac-init: steamac layer "),
                          let c = line.range(of: ": ", range: r.upperBound..<line.endIndex) {
                    layer = line[c.upperBound...].trimmingCharacters(in: .whitespaces)
                }
            }
        }
        add("guest build", build)
        add("layer", layer)
        add("exit", context.exitSummary)
        var text = "# Steam launcher problem report\n" + lines.joined(separator: "\n") + "\n"
        if !notes.isEmpty { text += "\n# Collection notes\n" + notes.map { "- " + $0 }.joined(separator: "\n") + "\n" }
        write("system-info.txt", ReportBundle.scrub(text))
    }

    // MARK: report.json / helpers

    /// The user's part (kept with the files so the folder can be attached to an issue by hand).
    func writeReport(description: String) {
        let obj: [String: Any] = [
            "report_id": shortId, "description": description,
            "origin": context.origin, "created": ISO8601DateFormatter().string(from: Date()),
            "included": ["launcher_logs": choices.launcherLogs, "guest_logs": choices.guestLogs, "screenshot": choices.screenshot],
            "notes": notes,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: dir + "/report.json"))
        }
    }

    /// Launcher log scrubbing (home folder, emails, IPs, user/computer names) plus Steam IDs,
    /// which the guest console may print.
    static func scrub(_ text: String) -> String {
        var out = text
        func replace(_ re: NSRegularExpression, _ with: (String) -> String) {
            let ns = out as NSString
            let matches = re.matches(in: out, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { return }
            let result = NSMutableString(string: out)
            for m in matches.reversed() { result.replaceCharacters(in: m.range, with: with(ns.substring(with: m.range))) }
            out = result as String
        }
        if out.contains("/Users/") { replace(homeRegex) { _ in "~" } }
        if out.contains("@") { replace(emailRegex) { m in m.hasPrefix(LauncherSettings.defaultDomain) ? m : "<email>" } }
        replace(ipv4Regex) { ip in ip.hasPrefix("127.") || ip.hasPrefix("192.168.127.") || ip == "0.0.0.0" ? ip : "<ip>" }
        if out.contains("steamac.tz=") { replace(timeZoneRegex) { _ in "steamac.tz=<redacted>" } }
        for re in identityRegexes { replace(re) { _ in "<redacted>" } }
        for (re, with) in steamIDRegexes {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: with)
        }
        return out
    }

    private static let homeRegex = try! NSRegularExpression(pattern: "/Users/[^/\\s\"':,;)]+")
    /// Not systemd instance units (getty@tty1.service) in the guest console.
    private static let emailRegex = try! NSRegularExpression(
        pattern: "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.(?!(?:service|socket|target|mount|automount|timer|path|slice|scope|device|swap)\\b)[A-Za-z]{2,}")
    private static let ipv4Regex = try! NSRegularExpression(pattern: "(?<![\\w.~-])(?:\\d{1,3}\\.){3}\\d{1,3}(?![\\w.~-])")
    private static let timeZoneRegex = try! NSRegularExpression(pattern: "steamac\\.tz=[^\\s\"']*")
    private static let steamIDRegexes: [(NSRegularExpression, String)] = [
        (try! NSRegularExpression(pattern: "\\[U:1:\\d+\\]"), "[U:1:<id>]"),
        (try! NSRegularExpression(pattern: "(?<!\\d)7656119\\d{10}(?!\\d)"), "<steamid>"),
    ]

    /// Names that identify the user or the Mac (whole words, 4+ characters). Local sources only:
    /// ProcessInfo.hostName and Host.current() resolve the name through DNS and block.
    private static let identityRegexes: [NSRegularExpression] = {
        var names = [NSUserName(), NSFullUserName()]
        var buf = [CChar](repeating: 0, count: Int(MAXHOSTNAMELEN) + 1)
        if gethostname(&buf, buf.count - 1) == 0 { names.append(String(cString: buf)) }
        if let computer = SCDynamicStoreCopyComputerName(nil, nil) { names.append(computer as String) }
        if let bonjour = SCDynamicStoreCopyLocalHostName(nil) { names.append(bonjour as String) }
        names += names.map { $0.replacingOccurrences(of: ".local", with: "") }
        return Set(names.filter { $0.count >= 4 }).compactMap {
            try? NSRegularExpression(pattern: "\\b" + NSRegularExpression.escapedPattern(for: $0) + "\\b", options: .caseInsensitive)
        }
    }()

    /// The last `maxBytes` of `data`, starting after a newline.
    static func lineTail(_ data: Data, maxBytes: Int) -> Data {
        guard data.count > maxBytes else { return data }
        let tail = data.suffix(maxBytes)
        guard let nl = tail.firstIndex(of: 10) else { return Data(tail) }
        return Data(tail[tail.index(after: nl)...])
    }

    static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    /// LC_UUID of a loaded image.
    static func loadedImageUUID(suffix: String) -> String? {
        for i in 0..<_dyld_image_count() {
            guard let name = _dyld_get_image_name(i), String(cString: name).hasSuffix(suffix),
                  let header = _dyld_get_image_header(i) else { continue }
            var p = UnsafeRawPointer(header).advanced(by: MemoryLayout<mach_header_64>.size)
            for _ in 0..<header.pointee.ncmds {
                let cmd = p.load(as: load_command.self)
                if cmd.cmd == LC_UUID {
                    let u = p.load(as: uuid_command.self).uuid
                    return UUID(uuid: u).uuidString.lowercased()
                }
                p = p.advanced(by: Int(cmd.cmdsize))
            }
        }
        return nil
    }

    /// "<uuid> (<path>)": LC_UUID of the loaded image, else of the file next to the loaded libkrun.
    static func libraryIdentity(_ lib: String) -> String? {
        if let uuid = loadedImageUUID(suffix: "/" + lib) { return uuid + " (loaded)" }
        var dir: String?
        for i in 0..<_dyld_image_count() {
            guard let n = _dyld_get_image_name(i) else { continue }
            let name = String(cString: n)
            if name.hasSuffix("/libkrun.2.dylib") || name.hasSuffix("/libkrun.dylib") { dir = (name as NSString).deletingLastPathComponent }
        }
        guard let dir else { return nil }
        let path = dir + "/" + lib
        return fileUUID(path).map { "\($0) (\(path))" }
    }

    /// LC_UUID of a Mach-O file (thin, or the arm64 slice of a universal one).
    static func fileUUID(_ path: String) -> String? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped), data.count > 64 else { return nil }
        return data.withUnsafeBytes { raw -> String? in
            func u32(_ o: Int) -> UInt32 { o + 4 <= raw.count ? raw.loadUnaligned(fromByteOffset: o, as: UInt32.self) : 0 }
            var base = 0
            if u32(0) == 0xbebafeca {   // FAT_MAGIC, big-endian
                for i in 0..<Int(UInt32(bigEndian: u32(4))) where UInt32(bigEndian: u32(8 + i * 20)) == 0x0100000c {   // CPU_TYPE_ARM64
                    base = Int(UInt32(bigEndian: u32(8 + i * 20 + 8)))
                }
            }
            guard u32(base) == 0xfeedfacf else { return nil }   // MH_MAGIC_64
            var p = base + 32
            for _ in 0..<u32(base + 16) {
                let cmd = u32(p), size = Int(u32(p + 4))
                if cmd == 0x1b, p + 24 <= raw.count {   // LC_UUID
                    let bytes = (0..<16).map { raw[p + 8 + $0] }
                    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8],
                                       bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15])).uuidString.lowercased()
                }
                guard size > 0 else { return nil }
                p += size
            }
            return nil
        }
    }

    /// "7.2.9-steamac #1 SMP PREEMPT Sun Oct 4 11:27:59 UTC 2026" from a raw arm64 Image.
    static func kernelVersion(image path: String) -> String? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return nil }
        let needle = Data("Linux version ".utf8)
        var from = data.startIndex
        while let r = data.range(of: needle, in: from..<data.endIndex) {
            let end = data[r.upperBound...].prefix(400).firstIndex { $0 == 0 || $0 == 10 } ?? min(data.endIndex, r.upperBound + 400)
            let text = String(decoding: data[r.upperBound..<end], as: UTF8.self)
            if let hash = text.range(of: " #"), text[hash.upperBound...].first?.isNumber == true {
                let release = text.prefix { $0 != " " }
                return (release + text[hash.lowerBound...]).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }
            from = r.upperBound
        }
        return nil
    }

    /// "<path>: 87.0 GB, 31.2 GB allocated; 412 GB free on the volume"
    static func diskInfo(_ path: String) -> String {
        var st = stat()
        guard stat(path, &st) == 0 else { return path + ": not readable" }
        let gb = { (n: Int64) in n < 1_000_000_000 ? String(format: "%.1f MB", Double(n) / 1e6) : String(format: "%.1f GB", Double(n) / 1e9) }
        var s = "\(path): \(gb(Int64(st.st_size))), \(gb(Int64(st.st_blocks) * 512)) allocated"
        if let free = (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage {
            s += "; \(gb(free)) free on the volume"
        }
        return s
    }
}
