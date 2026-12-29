import CryptoKit
import Darwin
import Foundation

/// Guest runtime components are not embedded in FX Steam Launcher.app (or its DMG).
/// They are downloaded on demand from GitHub into
/// ~/Library/Application Support/es.fxgam.steamac/guest-assets:
///   Image             raw arm64 kernel (release asset Image.gz)
///   debian-rootfs.img ext4 rootfs image for new disks / re-image (release asset debian-rootfs.img.gz)
///   gvproxy           virtio-net helper (pinned containers/gvisor-tap-vsock build)
///
/// Image.gz, debian-rootfs.img.gz and SHA256SUMS come from the newest published release of the
/// fork (pre-releases included) and are verified against that release's SHA256SUMS. gvproxy comes
/// from the pinned upstream GitHub release and its SHA-256 is pinned here.
enum GuestAssets {
    enum Asset: String, CaseIterable {
        case kernel = "Image"
        case rootfs = "debian-rootfs.img"
        case gvproxy = "gvproxy"

        var releaseAssetName: String? {
            switch self {
            case .kernel: return "Image.gz"
            case .rootfs: return "debian-rootfs.img.gz"
            case .gvproxy: return nil
            }
        }
    }

    struct Status {
        enum Phase { case preparing, downloading, extracting, verifying }
        var phase: Phase = .preparing
        var asset: Asset?
        /// Overall progress 0...1, nil while the total size is unknown.
        var fraction: Double?
        /// Non-localized technical detail (file name, transferred bytes).
        var detail = ""
    }

    struct Failure: LocalizedError, CustomStringConvertible {
        enum Kind {
            case noRelease, http(Int), rateLimited, missingChecksum, checksumMismatch
            case unexpectedSize, extractFailed, unreadableRelease, installFailed
        }

        let kind: Kind

        var description: String { errorDescription ?? "\(kind)" }

        var errorDescription: String? {
            switch kind {
            case .noRelease:
                return String(localized: "No GitHub release with the SteamOS components was found.")
            case .rateLimited:
                return String(localized: "GitHub's request limit for this network is reached; try again later.")
            case .http(let code):
                return String(localized: "The server answered HTTP \(code).")
            case .missingChecksum:
                return String(localized: "The GitHub release has no checksum for this component.")
            case .checksumMismatch:
                return String(localized: "The downloaded file is damaged (checksum mismatch).")
            case .unexpectedSize:
                return String(localized: "The downloaded file has an unexpected size.")
            case .extractFailed:
                return String(localized: "The downloaded archive could not be extracted.")
            case .unreadableRelease:
                return String(localized: "Unreadable answer from the server.")
            case .installFailed:
                return String(localized: "The downloaded component could not be installed.")
            }
        }
    }

    struct Cancelled: Error, CustomStringConvertible {
        var description: String { "cancelled" }
    }

    /// Cancel handle shared with the caller (progress window / Create Disk button).
    final class Job {
        private let lock = NSLock()
        private var cancelled = false
        private var task: URLSessionTask?

        func attach(_ task: URLSessionTask) {
            lock.lock()
            if cancelled {
                lock.unlock()
                task.cancel()
                return
            }
            self.task = task
            lock.unlock()
        }

        func detach() {
            lock.lock()
            task = nil
            lock.unlock()
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let task = task
            lock.unlock()
            task?.cancel()
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func checkCancelled() throws {
            if isCancelled { throw Cancelled() }
        }
    }

    // MARK: GitHub sources

    static let repository = "taisan11/steamac-debian"
    static let releasesURL = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=5")!
    /// Test hook (like UpdateCheck.urlEnv): another release JSON (a single release object or a list).
    static let releaseURLEnv = "STEAMAC_ASSETS_RELEASE_URL"

    /// Same pinned gvproxy as host/launcher/fetch-gvproxy.sh.
    static let gvproxyDownload = (
        version: "v0.8.9",
        size: Int64(25_386_768),
        url: URL(string: "https://github.com/containers/gvisor-tap-vsock/releases/download/v0.8.9/gvproxy-darwin")!,
        sha256: "c6f7b4bc7f21bf810b5cf54e04d979b014c5d96472a03a9e97fe62a00940067c"
    )

    // MARK: locations

    /// Where downloaded components are cached (Application Support, same domain as debian.img).
    static var directory: String { AppBundle.appSupportDir + "/guest-assets" }
    static var imagePath: String { directory + "/Image" }
    static var rootfsPath: String { directory + "/debian-rootfs.img" }
    static var gvproxyPath: String { directory + "/gvproxy" }

    private static func readableRegularFile(_ path: String) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              (attrs[.type] as? FileAttributeType) == .typeRegular,
              let size = (attrs[.size] as? NSNumber)?.uint64Value, size > 0 else { return false }
        return FileManager.default.isReadableFile(atPath: path)
    }

    static func isCompleteRootfsSize(_ path: String) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              (attrs[.type] as? FileAttributeType) == .typeRegular,
              let size = (attrs[.size] as? NSNumber)?.uint64Value else { return false }
        return size == DiskLayout.rootMiB * DiskLayout.mib
    }

    /// Existing kernel from a legacy app bundle, the dev build tree or the download cache.
    static func existingImagePath() -> String? {
        var candidates: [String] = []
        if let res = AppBundle.resources { candidates.append(res + "/Image") }
        if let out = Bundle.main.object(forInfoDictionaryKey: "SteamacBuildOut") as? String {
            candidates.append(out + "/Image")
        }
        candidates.append(imagePath)
        return candidates.first(where: readableRegularFile)
    }

    /// Existing rootfs from a legacy app bundle, the dev build tree / next to the dev binary or
    /// the download cache (which must have the expected 3 GiB size).
    static func existingRootfsPath() -> String? {
        var candidates: [String] = []
        if let res = AppBundle.resources { candidates.append(res + "/debian-rootfs.img") }
        if let out = Bundle.main.object(forInfoDictionaryKey: "SteamacBuildOut") as? String {
            candidates.append(out + "/debian-rootfs.img")
        }
        candidates.append((Bundle.main.bundlePath as NSString).deletingLastPathComponent + "/debian-rootfs.img")
        if let found = candidates.first(where: readableRegularFile) { return found }
        return isCompleteRootfsSize(rootfsPath) ? rootfsPath : nil
    }

    /// Existing gvproxy from a legacy app bundle, the download cache or the dev build tree.
    static func existingGvproxyPath() -> String? {
        var candidates: [String] = []
        if let res = AppBundle.resources { candidates.append(res + "/gvproxy") }
        candidates.append(gvproxyPath)
        if let out = Bundle.main.object(forInfoDictionaryKey: "SteamacBuildOut") as? String {
            candidates.append(out + "/host/bin/gvproxy")
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Components the app bundle needs before it can boot. The rootfs image is NOT included:
    /// it is downloaded only when installing a disk (Create Disk / --create-disk) and discarded
    /// again once that installation succeeds (discardRootfsIfCached).
    static func neededForLaunch() -> [Asset] {
        guard AppBundle.resources != nil else { return [] }
        var needed: [Asset] = []
        if existingImagePath() == nil { needed.append(.kernel) }
        if Gvproxy.locate(explicit: nil) == nil { needed.append(.gvproxy) }
        return needed
    }

    /// The rootfs image is only needed while installing (creating/re-imaging) a disk. Once the
    /// OS installation succeeded, discard the downloaded copy; a dev-tree or user-chosen image
    /// (a different path) is never touched.
    static func discardRootfsIfCached(_ usedPath: String) {
        let used = (usedPath as NSString).standardizingPath
        let cached = (rootfsPath as NSString).standardizingPath
        guard used == cached, FileManager.default.fileExists(atPath: cached) else { return }
        do {
            try FileManager.default.removeItem(atPath: cached)
            log("guest-assets: discarded cached debian-rootfs.img after OS installation")
        } catch {
            log("guest-assets: could not discard cached debian-rootfs.img: \(error)")
        }
    }

    // MARK: download / verify / install

    struct ReleaseInfo {
        let tag: String
        let urls: [String: URL]
        let sizes: [String: Int64]
        var checksumsURL: URL { urls["SHA256SUMS"]! }
    }

    /// Find the newest non-draft release that carries Image.gz, debian-rootfs.img.gz and SHA256SUMS.
    static func parseRelease(_ data: Data) throws -> ReleaseInfo {
        let json: Any
        do { json = try JSONSerialization.jsonObject(with: data) } catch { throw Failure(kind: .unreadableRelease) }
        let list: [[String: Any]]
        if let one = json as? [String: Any] { list = [one] }
        else if let many = json as? [[String: Any]] { list = many }
        else { throw Failure(kind: .unreadableRelease) }
        for release in list {
            if release["draft"] as? Bool == true { continue }
            guard let tag = release["tag_name"] as? String,
                  let assets = release["assets"] as? [[String: Any]] else { continue }
            var urls: [String: URL] = [:]
            var sizes: [String: Int64] = [:]
            for asset in assets {
                guard let name = asset["name"] as? String,
                      let text = asset["browser_download_url"] as? String,
                      let url = URL(string: text) else { continue }
                urls[name] = url
                if let size = asset["size"] as? NSNumber { sizes[name] = size.int64Value }
            }
            if urls["Image.gz"] != nil, urls["debian-rootfs.img.gz"] != nil, urls["SHA256SUMS"] != nil {
                return ReleaseInfo(tag: tag, urls: urls, sizes: sizes)
            }
        }
        throw Failure(kind: .noRelease)
    }

    /// `<sha256>  <filename>` lines as published by release.yml (`sha256sum *`).
    static func parseChecksums(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let parts = raw.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2 else { continue }
            var hash = String(parts[0]).lowercased()
            var name = String(parts[1])
            if hash.hasPrefix("\\") { hash.removeFirst() } // escaped binary-mode marker
            if name.hasPrefix("*") { name.removeFirst() }
            guard hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) else { continue }
            result[name] = hash
        }
        return result
    }

    static func sha256File(_ path: String) throws -> String {
        let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 4 << 20) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_000_000
        return mb >= 100 ? String(format: "%.0f MB", mb) : String(format: "%.1f MB", mb)
    }

    static func title(for phase: Status.Phase) -> String {
        switch phase {
        case .preparing, .downloading:
            return String(localized: "Downloading SteamOS components from GitHub…")
        case .extracting:
            return String(localized: "Extracting SteamOS components…")
        case .verifying:
            return String(localized: "Verifying SteamOS components…")
        }
    }

    /// User-facing message for a failed ensure(): friendly network text when it is a network
    /// error, otherwise the localized failure description.
    static func userMessage(for error: Error) -> String {
        if error is Cancelled { return "" }
        if NetworkFailure.isExpected(error) {
            return NetworkFailure.localizedMessage(error, server: .assets)
        }
        if let failure = error as? Failure { return failure.localizedDescription }
        return error.localizedDescription
    }

    /// Ensure every requested component exists in the cache, downloading missing ones from GitHub.
    /// Safe to call from a background thread; `progress` is called from the downloading thread.
    static func ensure(_ assets: [Asset], job: Job = Job(), progress: @escaping (Status) -> Void = { _ in }) throws {
        guard !assets.isEmpty else { return }
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let lockFD = open(directory + "/.lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        if lockFD >= 0 { _ = flock(lockFD, LOCK_EX) }
        defer {
            if lockFD >= 0 {
                _ = flock(lockFD, LOCK_UN)
                close(lockFD)
            }
        }
        try job.checkCancelled()

        // Re-check after taking the lock: another launcher instance may have finished first.
        var pending: [Asset] = []
        for asset in assets {
            switch asset {
            case .kernel: if existingImagePath() != nil { continue }
            case .rootfs: if existingRootfsPath() != nil { continue }
            case .gvproxy: if existingGvproxyPath() != nil { continue }
            }
            pending.append(asset)
        }
        if pending.isEmpty {
            progress(Status(phase: .verifying, fraction: 1))
            return
        }

        let needsRelease = pending.contains { $0 != .gvproxy }
        var release: ReleaseInfo?
        var checksums: [String: String] = [:]
        if needsRelease {
            progress(Status(phase: .preparing))
            let info = try fetchRelease(job: job)
            let sumsData = try httpData(info.checksumsURL, job: job)
            guard let sumsText = String(data: sumsData, encoding: .utf8) else {
                throw Failure(kind: .unreadableRelease)
            }
            checksums = parseChecksums(sumsText)
            release = info
            try? info.tag.write(toFile: directory + "/release.txt", atomically: true, encoding: .utf8)
            log("guest-assets: release \(info.tag) (\(repository))")
        }

        struct Task {
            let asset: Asset
            let url: URL
            let target: String
            let expectedSHA256: String
            let expectedDownloadSize: Int64
            let expectedFinalSize: UInt64?
            let decompress: Bool
            let downloadName: String
        }

        var tasks: [Task] = []
        var totalBytes: Int64 = 0
        for asset in pending {
            switch asset {
            case .kernel, .rootfs:
                guard let info = release, let name = asset.releaseAssetName,
                      let url = info.urls[name] else { throw Failure(kind: .noRelease) }
                guard let sha = checksums[name] else { throw Failure(kind: .missingChecksum) }
                let target = asset == .kernel ? imagePath : rootfsPath
                let finalSize: UInt64? = asset == .rootfs ? DiskLayout.rootMiB * DiskLayout.mib : nil
                let size = max(0, info.sizes[name] ?? 0)
                tasks.append(Task(asset: asset, url: url, target: target, expectedSHA256: sha,
                                  expectedDownloadSize: size, expectedFinalSize: finalSize,
                                  decompress: true, downloadName: name))
                totalBytes += size
            case .gvproxy:
                tasks.append(Task(asset: .gvproxy, url: gvproxyDownload.url, target: gvproxyPath,
                                  expectedSHA256: gvproxyDownload.sha256,
                                  expectedDownloadSize: gvproxyDownload.size, expectedFinalSize: nil,
                                  decompress: false, downloadName: gvproxyDownload.url.lastPathComponent))
                totalBytes += gvproxyDownload.size
            }
        }

        var completedBytes: Int64 = 0
        for task in tasks {
            try job.checkCancelled()
            let tempDownload = directory + "/.\(task.asset.rawValue).download-\(getpid())"
            let tempExtract = directory + "/.\(task.asset.rawValue).extract-\(getpid())"
            defer {
                try? FileManager.default.removeItem(atPath: tempDownload)
                try? FileManager.default.removeItem(atPath: tempExtract)
            }
            let base = completedBytes
            let label = task.downloadName
            try download(task.url, to: tempDownload, job: job, expectedSize: task.expectedDownloadSize) { bytes, total in
                let usedTotal = total > 0 ? total : task.expectedDownloadSize
                let fraction: Double? = totalBytes > 0
                    ? max(0, min(1, Double(base + bytes) / Double(totalBytes)))
                    : nil
                progress(Status(phase: .downloading, asset: task.asset, fraction: fraction,
                                detail: "\(label) · \(formatBytes(bytes)) / \(formatBytes(usedTotal))"))
            }
            try job.checkCancelled()
            progress(Status(phase: .verifying, asset: task.asset,
                            fraction: totalBytes > 0 ? Double(base) / Double(totalBytes) : nil,
                            detail: task.asset.rawValue))
            let got = try sha256File(tempDownload)
            guard got == task.expectedSHA256 else { throw Failure(kind: .checksumMismatch) }
            if task.decompress {
                progress(Status(phase: .extracting, asset: task.asset,
                                fraction: totalBytes > 0 ? Double(base) / Double(totalBytes) : nil,
                                detail: task.asset.rawValue))
                try extractGzip(tempDownload, to: tempExtract, expectedSize: task.expectedFinalSize, job: job)
                try install(tempExtract, at: task.target, mode: 0o644)
            } else {
                try install(tempDownload, at: task.target, mode: 0o755)
            }
            completedBytes += task.expectedDownloadSize
            log("guest-assets: \(task.asset.rawValue) ready (\(task.asset == .gvproxy ? "downloaded" : "verified from GitHub"))")
            progress(Status(phase: .verifying, asset: task.asset,
                            fraction: totalBytes > 0 ? min(1, Double(completedBytes) / Double(totalBytes)) : nil))
            try job.checkCancelled()
        }
        progress(Status(phase: .verifying, fraction: 1))
    }

    private static func install(_ source: String, at dest: String, mode: mode_t) throws {
        guard chmod(source, mode) == 0, rename(source, dest) == 0 else {
            throw Failure(kind: .installFailed)
        }
    }

    private static func fetchRelease(job: Job) throws -> ReleaseInfo {
        let override = ProcessInfo.processInfo.environment[releaseURLEnv].flatMap { $0.isEmpty ? nil : URL(string: $0) }
        let url = override ?? releasesURL
        let data = try httpData(url, job: job)
        return try parseRelease(data)
    }

    private static func httpData(_ url: URL, job: Job) throws -> Data {
        try job.checkCancelled()
        if url.isFileURL { return try Data(contentsOf: url) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("FXSteamLauncher/\(UpdateChecker.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let semaphore = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var resultData: Data?
        var resultResponse: URLResponse?
        var resultError: Error?
        let task = session.dataTask(with: request) { data, response, error in
            lock.lock()
            resultData = data
            resultResponse = response
            resultError = error
            lock.unlock()
            semaphore.signal()
        }
        job.attach(task)
        task.resume()
        semaphore.wait()
        job.detach()
        lock.lock()
        let data = resultData, response = resultResponse, error = resultError
        lock.unlock()
        if job.isCancelled { throw Cancelled() }
        if let error {
            if (error as NSError).code == NSURLErrorCancelled { throw Cancelled() }
            throw error
        }
        try checkHTTP(response)
        guard let data else { throw Failure(kind: .unreadableRelease) }
        return data
    }

    private static func checkHTTP(_ response: URLResponse?) throws {
        guard let http = response as? HTTPURLResponse else { return }
        if (200...299).contains(http.statusCode) { return }
        if http.statusCode == 429
            || (http.statusCode == 403 && http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0") {
            throw Failure(kind: .rateLimited)
        }
        throw Failure(kind: .http(http.statusCode))
    }

    /// Synchronous one-file download (URLSession download task, so large files are not held in
    /// memory). `progress` gets (written, expected) bytes.
    static func download(_ url: URL, to destination: String, job: Job, expectedSize: Int64,
                         progress: @escaping (Int64, Int64) -> Void) throws {
        try job.checkCancelled()
        try? FileManager.default.removeItem(atPath: destination)
        if url.isFileURL {
            try FileManager.default.copyItem(at: URL(fileURLWithPath: url.path), to: URL(fileURLWithPath: destination))
            let size = (try? FileManager.default.attributesOfItem(atPath: destination)[.size] as? NSNumber)?.int64Value ?? 0
            progress(size, size)
            return
        }
        let delegate = FileDownloadDelegate(destination: destination, job: job, expectedSize: expectedSize, onProgress: progress)
        try delegate.run(url: url)
    }

    /// Streamgunzip into `out`, skipping all-zero chunks so the 3 GiB rootfs stays sparse on APFS.
    static func extractGzip(_ gz: String, to out: String, expectedSize: UInt64?, job: Job) throws {
        try job.checkCancelled()
        try? FileManager.default.removeItem(atPath: out)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        process.arguments = ["-dc", gz]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let fd = open(out, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o644)
        guard fd >= 0 else {
            process.terminate()
            process.waitUntilExit()
            throw Failure(kind: .extractFailed)
        }
        var ok = false
        defer {
            close(fd)
            if !ok { try? FileManager.default.removeItem(atPath: out) }
        }
        let reader = pipe.fileHandleForReading
        var written: UInt64 = 0
        let zeroPage = [UInt8](repeating: 0, count: 4096)
        do {
            while true {
                try job.checkCancelled()
                let chunk = try reader.read(upToCount: 4 << 20) ?? Data()
                if chunk.isEmpty { break }
                if let expectedSize, written + UInt64(chunk.count) > expectedSize {
                    throw Failure(kind: .unexpectedSize)
                }
                try zeroPage.withUnsafeBufferPointer { zeros in
                    try chunk.withUnsafeBytes { raw in
                        guard let base = raw.baseAddress, let zero = zeros.baseAddress else { return }
                        var offset = 0
                        while offset < raw.count {
                            let length = min(4096, raw.count - offset)
                            // Leave 4 KiB zero pages as holes: the 3 GiB rootfs image stays sparse.
                            if memcmp(base.advanced(by: offset), zero, length) != 0 {
                                var done = 0
                                while done < length {
                                    let n = pwrite(fd, base.advanced(by: offset + done), length - done,
                                                   off_t(written + UInt64(offset + done)))
                                    if n < 0 {
                                        if errno == EINTR { continue }
                                        throw Failure(kind: .installFailed)
                                    }
                                    if n == 0 { throw Failure(kind: .installFailed) }
                                    done += n
                                }
                            }
                            offset += length
                        }
                    }
                }
                written += UInt64(chunk.count)
            }
            process.waitUntilExit()
            guard process.terminationStatus == 0, written > 0 else { throw Failure(kind: .extractFailed) }
            if let expectedSize, written != expectedSize { throw Failure(kind: .unexpectedSize) }
            guard ftruncate(fd, off_t(written)) == 0 else { throw Failure(kind: .installFailed) }
            ok = true
        } catch {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
            throw error
        }
    }

    // MARK: self test (--selftest-settings)

    static func selfCheck() -> [String] {
        var failures: [String] = []
        let json = """
        [
          {"tag_name": "draft", "draft": true, "assets": []},
          {"tag_name": "no-assets", "draft": false, "assets": []},
          {"tag_name": "nightly-test", "draft": false, "prerelease": true, "assets": [
            {"name": "Image.gz", "browser_download_url": "https://example.com/Image.gz", "size": 11},
            {"name": "debian-rootfs.img.gz", "browser_download_url": "https://example.com/debian-rootfs.img.gz", "size": 22},
            {"name": "SHA256SUMS", "browser_download_url": "https://example.com/SHA256SUMS", "size": 33}
          ]}
        ]
        """
        do {
            let release = try parseRelease(Data(json.utf8))
            if release.tag != "nightly-test" { failures.append("guest assets: wrong release \(release.tag)") }
            if release.urls["Image.gz"]?.absoluteString != "https://example.com/Image.gz" {
                failures.append("guest assets: Image.gz URL not parsed")
            }
            if release.sizes["debian-rootfs.img.gz"] != 22 {
                failures.append("guest assets: asset size not parsed")
            }
        } catch {
            failures.append("guest assets: release parse failed: \(error)")
        }
        let hashA = String(repeating: "a", count: 64)
        let hashB = String(repeating: "B", count: 64)
        let sums = parseChecksums("\(hashA)  Image.gz\n\(hashB) *debian-rootfs.img.gz\nbad line\n")
        if sums["Image.gz"] != hashA { failures.append("guest assets: Image.gz checksum not parsed") }
        if sums["debian-rootfs.img.gz"] != hashB.lowercased() { failures.append("guest assets: rootfs checksum not normalized") }
        if sums.count != 2 { failures.append("guest assets: checksum parser accepted a bad line") }
        log("selftest-settings: guest assets: \(failures.isEmpty ? "ok" : "FAIL: \(failures.joined(separator: "; "))")")
        return failures
    }
}

/// URLSessionDownloadDelegate for GuestAssets.download: runs one task synchronously with a
/// semaphore and reports progress; the delegate queue delivers callbacks off the main thread.
final class FileDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let destination: String
    private let job: GuestAssets.Job
    private let expectedSize: Int64
    private let onProgress: (Int64, Int64) -> Void
    private let semaphore = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var result: Result<Void, Error>?
    private var finished = false

    init(destination: String, job: GuestAssets.Job, expectedSize: Int64,
         onProgress: @escaping (Int64, Int64) -> Void) {
        self.destination = destination
        self.job = job
        self.expectedSize = expectedSize
        self.onProgress = onProgress
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        self.result = result
        lock.unlock()
        semaphore.signal()
    }

    func run(url: URL) throws {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 1800
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "steamac.guest-assets.download"
        let session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.setValue("FXSteamLauncher/\(UpdateChecker.currentVersion)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: request)
        job.attach(task)
        task.resume()
        semaphore.wait()
        job.detach()
        lock.lock()
        let outcome = result
        lock.unlock()
        switch outcome {
        case .success: return
        case .failure(let error): throw error
        case .none: throw GuestAssets.Failure(kind: .extractFailed)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        if job.isCancelled {
            downloadTask.cancel()
            return
        }
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedSize
        onProgress(totalBytesWritten, total)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse {
            if (200...299).contains(http.statusCode) {
                // ok
            } else if http.statusCode == 429
                        || (http.statusCode == 403 && http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0") {
                finish(.failure(GuestAssets.Failure(kind: .rateLimited)))
                return
            } else {
                finish(.failure(GuestAssets.Failure(kind: .http(http.statusCode))))
                return
            }
        }
        do {
            try? FileManager.default.removeItem(atPath: destination)
            try FileManager.default.moveItem(at: location, to: URL(fileURLWithPath: destination))
            finish(.success(()))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            if job.isCancelled || (error as NSError).code == NSURLErrorCancelled {
                finish(.failure(GuestAssets.Cancelled()))
            } else {
                finish(.failure(error))
            }
        } else {
            // didFinishDownloadingTo normally finished already; without it the download failed.
            finish(.failure(GuestAssets.Failure(kind: .extractFailed)))
        }
    }
}
