import Foundation

/// Queue a rootfs replacement for a running launcher: the Settings window downloads the latest
/// rootfs from GitHub, writes this request into the supervisor's run directory and requests a
/// restart. Once the VM process has stopped, the supervisor applies it with `DiskCreator` before
/// the next boot and discards the downloaded image again.
enum DiskRootfs {
    struct Request: Codable {
        let path: String
        let rootfsImage: String
    }

    static let fileName = "update-rootfs.json"

    static func queue(path: String, rootfsImage: String, runDir: String) throws {
        let request = Request(path: path, rootfsImage: rootfsImage)
        try JSONEncoder().encode(request)
            .write(to: URL(fileURLWithPath: runDir + "/" + fileName), options: .atomic)
    }

    static func applyPending(runDir: String, disks: [DiskSpec]) throws {
        let url = URL(fileURLWithPath: runDir + "/" + fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let request = try JSONDecoder().decode(Request.self, from: Data(contentsOf: url))
        guard disks.contains(where: { !$0.readOnly && $0.path == request.path }) else {
            throw OptionError("the disk selected for the root filesystem update is no longer the next boot's writable disk",
                              localized: String(localized: "The disk selected for the root filesystem update is no longer the next boot's writable disk."))
        }
        try DiskCreator.reimageRootfs(disk: request.path, rootfsImage: request.rootfsImage)
        GuestAssets.discardRootfsIfCached(request.rootfsImage)
        try FileManager.default.removeItem(at: url)
        log("update-rootfs: \(request.path) updated from \(request.rootfsImage)")
    }
}
