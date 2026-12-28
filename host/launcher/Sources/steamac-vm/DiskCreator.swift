import CryptoKit
import Darwin
import Foundation

/// Creation of a steamac-debian disk (Phase 3, single rootfs + home):
///   GPT with p1 "rootfs" (the ext4 rootfs image, fixed size DiskLayout.rootMiB) and p2 "home"
///   (zeroed: the guest formats it on first boot and grows it on later boots through fstab
///   x-systemd.growfs). The rootfs image is a local file (bundled with the app, in the dev build
///   tree, or chosen by the user). Synchronous: run off the main thread; `cancel()` from any thread.
final class DiskCreator {
    struct Request {
        var path: String
        var homeGiB = DiskLayout.defaultHomeGiB
        /// ext4 rootfs partition image (size must equal DiskLayout.rootMiB).
        var rootfsImage: String
    }

    struct Status: Equatable {
        var title: String
        var detail = ""
        var localizedTitle: String
        var localizedDetail: String
        /// Overall 0...1.
        var fraction: Double
        /// The `segments` key (write, rootfs, finish).
        var stage = ""
    }

    struct Result {
        let path: String
        let gpt: GPT
        let rootfsBytes: UInt64
    }

    struct Cancelled: Error, CustomStringConvertible { var description: String { "cancelled" } }

    static var defaultPath: String { AppBundle.appSupportDir + "/debian.img" }
    static func diskTemp(_ path: String) -> String { path + ".partial" }

    /// Creation lock for a disk at `path` (same Caches-or-beside-the-disk rule as before).
    static func cacheRoot(forDisk path: String) -> String {
        let volume = { (p: String) in
            (try? URL(fileURLWithPath: p).resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
        }
        if let home = volume(NSHomeDirectory()), let disk = volume((path as NSString).deletingLastPathComponent),
           home.isEqual(disk) {
            return NSHomeDirectory() + "/Library/Caches/" + LauncherSettings.defaultDomain
        }
        return path + ".cache"
    }

    /// Rootfs image shipped in the app bundle, in the dev build tree, or next to the bundle.
    static var defaultRootfsImage: String? {
        var candidates: [String] = []
        if let r = AppBundle.resources { candidates.append(r + "/debian-rootfs.img") }
        if let out = Bundle.main.object(forInfoDictionaryKey: "SteamacBuildOut") as? String {
            candidates.append(out + "/debian-rootfs.img")
        }
        candidates.append((Bundle.main.bundlePath as NSString).deletingLastPathComponent + "/debian-rootfs.img")
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    /// Overall-bar segments (start, weight) in percent.
    private static let segments: [String: (Double, Double)] = [
        "write": (0, 10), "rootfs": (10, 88), "finish": (98, 2),
    ]

    static func overallFraction(stage: String, _ fraction: Double) -> Double {
        let (start, weight) = segments[stage] ?? (0, 0)
        return (start + weight * max(0, min(1, fraction))) / 100
    }

    /// Called on the worker thread.
    var onStatus: ((Status) -> Void)?
    private let lock = NSLock()
    private var cancelledFlag = false

    func cancel() {
        lock.lock()
        cancelledFlag = true
        lock.unlock()
    }

    private var cancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelledFlag
    }

    private func checkCancel() throws { if cancelled { throw Cancelled() } }

    private func report(_ title: String, _ detail: String = "", _ stage: String, _ fraction: Double) {
        let f = DiskCreator.overallFraction(stage: stage, fraction)
        onStatus?(Status(title: title, detail: detail, localizedTitle: title, localizedDetail: detail, fraction: f, stage: stage))
    }

    /// Total disk bytes for a home size (1 MiB GPT head + partitions + 1 MiB backup GPT).
    static func diskBytes(homeGiB: Int, rootMiB: UInt64 = DiskLayout.rootMiB) -> UInt64 {
        (1 + rootMiB + UInt64(homeGiB) * 1024 + 1) * DiskLayout.mib
    }

    static func acquireCreationLock(cacheRoot: String) throws -> Int32 {
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)
        let path = cacheRoot + "/creation.lock"
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw OptionError("cannot open \(path): \(String(cString: strerror(errno)))") }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            throw OptionError("another disk creation is running (wait for it to finish or cancel it)",
                              localized: String(localized: "another disk creation is running (wait for it to finish or cancel it)"))
        }
        return fd
    }

    func run(_ r: Request) throws -> Result {
        let path = (r.path as NSString).standardizingPath
        guard (8...4096).contains(r.homeGiB) else {
            throw OptionError("home size must be 8..4096 GiB", localized: String(localized: "home size must be 8..4096 GiB"))
        }
        let rootfs = (r.rootfsImage as NSString).standardizingPath
        let attrs = try FileManager.default.attributesOfItem(atPath: rootfs)
        let rootfsBytes = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        guard rootfsBytes == DiskLayout.rootMiB * DiskLayout.mib else {
            throw OptionError("\(rootfs): expected a \(DiskLayout.rootMiB) MiB rootfs image, got \(rootfsBytes) bytes",
                              localized: String(localized: "\(rootfs): not a valid root filesystem image"))
        }
        let directory = (path as NSString).deletingLastPathComponent
        let cacheRoot = DiskCreator.cacheRoot(forDisk: path)
        let lockFd = try DiskCreator.acquireCreationLock(cacheRoot: cacheRoot)
        defer { close(lockFd) }
        _ = try DiskCreationFilesystem.preflight(directory: directory, diskBytes: rootfsBytes + 256 * DiskLayout.mib,
                                                rootfsBytes: rootfsBytes)
        let partial = DiskCreator.diskTemp(path)
        try? FileManager.default.removeItem(atPath: partial)
        let fd = open(partial, O_RDWR | O_CREAT | O_TRUNC | O_CLOEXEC, 0o644)
        guard fd >= 0 else { throw OptionError("\(partial): \(String(cString: strerror(errno)))") }
        var ok = false
        defer {
            close(fd)
            if !ok { try? FileManager.default.removeItem(atPath: partial) }
        }

        let table = DiskLayout.table(homeGiB: r.homeGiB)
        let total = table.sectors * DiskLayout.sector
        try checkCancel()
        report("Creating the disk…", path, "write", 0.1)
        guard ftruncate(fd, off_t(total)) == 0 else {
            throw OptionError("truncate \(partial): \(String(cString: strerror(errno)))")
        }
        try GPT.pwriteAll(fd, table.primaryBytes(), at: 0)
        try GPT.pwriteAll(fd, table.backupBytes(), at: (table.sectors - 1 - GPT.entryArraySectors) * DiskLayout.sector)
        guard let rootEntry = table.entry("rootfs") else { throw OptionError("rootfs partition missing") }

        report("Writing the root filesystem…", rootfs, "rootfs", 0)
        try DiskCreator.copySparse(from: rootfs, size: rootfsBytes, into: fd, at: rootEntry.firstLBA * DiskLayout.sector,
                                   cancelled: { self.cancelled }) { f in
            self.report("Writing the root filesystem…", rootfs, "rootfs", f)
        }
        try checkCancel()
        guard fsync(fd) == 0 else { throw OptionError("sync \(partial): \(String(cString: strerror(errno)))") }
        let readBack = try GPT.readStrict(fd: fd, path: partial)
        guard readBack == table else { throw OptionError("\(partial): GPT verification failed after writing") }
        report("Finishing…", path, "finish", 1)
        try DiskCreationFilesystem.publish(partial: partial, destination: path)
        ok = true
        log("create-disk: \(path): rootfs \(rootfsBytes >> 20) MiB, home \(r.homeGiB) GiB")
        return Result(path: path, gpt: table, rootfsBytes: rootfsBytes)
    }

    /// Replace the rootfs partition (p1) with a new rootfs image, keeping the home partition (p2).
    /// The VM must be stopped; the caller holds the disk lock or this takes it.
    static func reimageRootfs(disk path: String, rootfsImage: String, progress: ((Double) -> Void)? = nil) throws {
        let rootfs = (rootfsImage as NSString).standardizingPath()
        let attrs = try FileManager.default.attributesOfItem(atPath: rootfs)
        let rootfsBytes = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        let fd = try DiskLock.lock(path, writable: true)
        defer { close(fd) }
        let table = try GPT.readStrict(fd: fd, path: path)
        guard let rootEntry = table.entry("rootfs"), let home = table.entry("home"),
              rootEntry.type == DiskLayout.typeRoot, home.type == DiskLayout.typeHome else {
            throw OptionError("\(path): not a steamac-debian disk (rootfs + home partitions)")
        }
        let partBytes = rootEntry.sectors * 512
        guard rootfsBytes == partBytes else {
            throw OptionError("\(rootfs): expected \(partBytes) bytes to match the rootfs partition, got \(rootfsBytes)")
        }
        // Zero the old rootfs partition first so stale blocks never survive, then copy sparsely.
        let zero = [UInt8](repeating: 0, count: 1 << 20)
        var at = rootEntry.firstLBA * 512
        let end = at + partBytes
        while at < end {
            let n = Int(min(UInt64(zero.count), end - at))
            try zero.withUnsafeBytes { try GPT.pwriteAll(fd, UnsafeRawBufferPointer(rebasing: $0[0..<n]), at: at) }
            at += UInt64(n)
        }
        try copySparse(from: rootfs, size: rootfsBytes, into: fd, at: rootEntry.firstLBA * 512) { progress?($0) }
        guard fsync(fd) == 0 else { throw OptionError("sync \(path): \(String(cString: strerror(errno)))") }
        log("reimage-rootfs: \(path) rootfs partition updated; home partition kept")
    }

    /// Sparse copy: only non-zero 1 MiB chunks are written (the rootfs image has holes).
    static func copySparse(from src: String, size: UInt64, into fd: Int32, at offset: UInt64,
                           cancelled: () -> Bool = { false }, progress: ((Double) -> Void)? = nil) throws {
        let sfd = open(src, O_RDONLY)
        guard sfd >= 0 else { throw OptionError("\(src): \(String(cString: strerror(errno)))") }
        defer { close(sfd) }
        let chunk = 1 << 20
        var buf = [UInt8](repeating: 0, count: chunk)
        var done: UInt64 = 0
        while done < size {
            if cancelled() { throw Cancelled() }
            let want = Int(min(UInt64(chunk), size - done))
            let n = buf.withUnsafeMutableBytes { pread(sfd, $0.baseAddress!, want, off_t(done)) }
            if n < 0 {
                if errno == EINTR { continue }
                throw OptionError("read \(src): \(String(cString: strerror(errno)))")
            }
            if n == 0 { throw OptionError("\(src): unexpected end of file at \(done)") }
            if buf[0..<n].contains(where: { $0 != 0 }) {
                try buf.withUnsafeBytes { try GPT.pwriteAll(fd, UnsafeRawBufferPointer(rebasing: $0[0..<n]), at: offset + done) }
            }
            done += UInt64(n)
            progress?(Double(done) / Double(size))
        }
    }
}

private extension String {
    func standardizingPath() -> String { (self as NSString).standardizingPath }
}
