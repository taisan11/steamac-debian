import Darwin
import Foundation

/// Exit status and kernel reason of the VM process (supervisor side).
struct VMExit {
    /// Exit status, or 128 + the signal that killed it.
    var status: Int32
    /// The VM process (0 when it never started).
    var pid: pid_t = 0
    /// kevent NOTE_EXIT_DETAIL bits, nil when the exit was not observed.
    var detail: UInt32?
    /// Lifetime peak phys_footprint, bytes (a zombie's current footprint is already 0).
    var peakFootprint: UInt64?

    var signal: Int32 { status > 128 ? status - 128 : 0 }

    /// Basic kernel exit reason (namespace + code, never a PID, name or raw payload).
    struct KernelReason {
        let namespace: UInt32
        let code: UInt64

        static func read(pid: pid_t) -> Self? {
            var info = proc_exitreasonbasicinfo()
            let size = Int32(MemoryLayout.size(ofValue: info))
            // XNU bsd/sys/proc_info_private.h: PROC_PIDEXITREASONBASICINFO.
            guard proc_pidinfo(pid, 25, 0, &info, size) == size, info.beri_namespace != 0 else { return nil }
            return Self(namespace: info.beri_namespace, code: info.beri_code)
        }
    }
    var reason: KernelReason?
    var memoryFlag: Bool { (detail ?? 0) & UInt32(NOTE_EXIT_MEMORY) != 0 }

    var killReason: String {
        if memoryFlag { return "jetsam" }
        if (detail ?? 0) & UInt32(NOTE_EXIT_CSERROR) != 0 { return "codesigning" }
        // XNU bsd/sys/reason.h.
        switch reason?.namespace {
        case 1: return "jetsam"
        case 2: return "signal"
        case 3: return "codesigning"
        case 15: return "runningboard"
        case 20: return "watchdog"
        case 21: return "metal"
        default: return "unknown"
        }
    }

    func footprintSummary(vmMemoryMiB: String?, physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> String {
        var text = "VM memory \(vmMemoryMiB ?? "?") MiB; VM process peak footprint "
            + (peakFootprint.map(HostMemory.gib) ?? "?")
        if let peakFootprint {
            if let vmMemoryMiB, let mib = Double(vmMemoryMiB), mib > 0 {
                text += String(format: "; peak/guest-RAM=%.2fx", Double(peakFootprint) / (mib * 1_048_576))
            }
            if physicalMemory > 0 {
                text += String(format: "; peak/host-RAM=%.2fx", Double(peakFootprint) / Double(physicalMemory))
            }
        }
        return text + "; guest RAM is not a process limit (GPU/renderer allocations are additional)"
    }

    /// phys_footprint and its lifetime peak of a running or zombie process, bytes.
    static func footprint(pid: pid_t) -> (current: UInt64, peak: UInt64)? {
        var ri = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &ri) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return rc == 0 ? (ri.ri_phys_footprint, ri.ri_lifetime_max_phys_footprint) : nil
    }

    static func signalName(_ sig: Int32) -> String {
        switch sig {
        case SIGABRT: return "SIGABRT"
        case SIGSEGV: return "SIGSEGV"
        case SIGBUS: return "SIGBUS"
        case SIGILL: return "SIGILL"
        case SIGTRAP: return "SIGTRAP"
        case SIGFPE: return "SIGFPE"
        case SIGKILL: return "SIGKILL"
        case SIGTERM: return "SIGTERM"
        case SIGINT: return "SIGINT"
        case SIGHUP: return "SIGHUP"
        case SIGPIPE: return "SIGPIPE"
        case SIGSYS: return "SIGSYS"
        default: return "signal \(sig)"
        }
    }

    static let killedSummary = "VM process killed (SIGKILL — memory pressure or force quit)"

    /// "VM process crashed (SIGABRT)" / "VM process killed (SIGKILL …)" / "VM process exited with status 1".
    static func exitSummary(status: Int32) -> String {
        guard status > 128 else { return "VM process exited with status \(status)" }
        let signal = status - 128
        return signal == SIGKILL ? killedSummary : "VM process crashed (\(signalName(signal)))"
    }

    /// UI counterpart; exitSummary stays English in reports and logs.
    static func localizedExitSummary(status: Int32) -> String {
        guard status > 128 else { return String(localized: "VM process exited with status \(status)") }
        let signal = status - 128
        return signal == SIGKILL
            ? String(localized: "VM process killed (SIGKILL — memory pressure or force quit)")
            : String(localized: "VM process crashed (\(signalName(signal)))")
    }
}

/// Process-level lifecycle conventions between supervisor and VM process.
enum VMLifecycle {
    /// Exit status of a force quit (a second shutdown request, the app menu's Force Quit). It tells
    /// the supervisor the user asked for it without the user-exit marker.
    static let forceQuitStatus: Int32 = 3

    /// An expected startup refusal already explained by the VM process (e.g. a disk lock race).
    static let startupRejectedStatus: Int32 = 4

    /// Ways to ask a process to end (logout, `kill`, ^C, the terminal closing).
    static let terminationSignals: Set<Int32> = [SIGTERM, SIGINT, SIGHUP]

    /// The VM process ended in a way the user did not ask for: a crash signal, SIGKILL, or a
    /// non-zero exit without a user request (window close, menu, signal, restart; a force quit exits
    /// with forceQuitStatus). SIGPIPE is no crash either.
    static func unexpectedExit(status: Int32, runDir dir: String) -> Bool {
        guard status != 0, status != forceQuitStatus, status != startupRejectedStatus else { return false }
        let signal = status > 128 ? status - 128 : 0
        if terminationSignals.contains(signal) || signal == SIGPIPE { return false }
        let userExit = FileManager.default.fileExists(atPath: dir + "/user-exit")
        return !(userExit && (signal == 0 || signal == SIGKILL))
    }

    /// The VM process marks a user-requested exit (window close, menu, signal, restart).
    static func noteUserExit() {
        guard let dir = Supervisor.runDir else { return }
        FileManager.default.createFile(atPath: dir + "/user-exit", contents: nil)
    }
}
