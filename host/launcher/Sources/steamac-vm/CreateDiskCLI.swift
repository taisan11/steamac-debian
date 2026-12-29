import Darwin
import Foundation

/// `steamac-vm --create-disk PATH [--home-gib N] [--rootfs IMAGE]`: DiskCreator without UI
/// (same code as Settings > Advanced "Create New Disk…"). Progress goes to stderr; SIGINT/SIGTERM
/// cancel. The rootfs image defaults to the bundled / dev build tree or GitHub-downloaded
/// `debian-rootfs.img`.
enum CreateDiskCLI {
    /// --rootfs IMAGE, else the local/cached rootfs, else (inside the app bundle) download it from
    /// GitHub. Console output; no UI.
    private static func resolveRootfs(_ o: Options) -> String? {
        if let explicit = o.createRootfs { return explicit }
        if let local = DiskCreator.defaultRootfsImage { return local }
        guard AppBundle.resources != nil else { return nil }
        log("guest-assets: downloading debian-rootfs.img from GitHub")
        do {
            try GuestAssets.ensure([.rootfs]) { s in
                let pct = s.fraction.map { String(format: " %3d%%", Int($0 * 100)) } ?? ""
                log("guest-assets: \(GuestAssets.title(for: s.phase))\(pct)" + (s.detail.isEmpty ? "" : " · \(s.detail)"))
            }
            return GuestAssets.rootfsPath
        } catch {
            log("guest-assets: \(GuestAssets.userMessage(for: error))")
            return nil
        }
    }

    static func run(_ o: Options, settings: LauncherSettings) -> Never {
        guard let rootfs = resolveRootfs(o) else {
            log("create-disk: no rootfs image found (build it with scripts/debian/build.sh or pass --rootfs IMAGE)")
            exit(2)
        }
        let creator = DiskCreator()
        let request = DiskCreator.Request(path: o.createDisk!, homeGiB: o.createHomeGiB, rootfsImage: rootfs)
        var lastLine = ""
        var lastPercent = -1
        creator.onStatus = { s in
            let pct = Int(s.fraction * 100)
            let line = s.title
            guard line != lastLine || pct != lastPercent else { return }
            lastLine = line
            lastPercent = pct
            log("create-disk: [\(String(format: "%3d", pct))%] \(s.title)" + (s.detail.isEmpty ? "" : " · \(s.detail)"))
        }
        var sources: [DispatchSourceSignal] = []
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .global())
            src.setEventHandler {
                log("create-disk: cancelling…")
                creator.cancel()
            }
            src.resume()
            sources.append(src)
        }
        log("create-disk: \(request.path) (rootfs \(rootfs), home \(request.homeGiB) GiB)")
        do {
            let r = try withExtendedLifetime(sources) { try creator.run(request) }
            GuestAssets.discardRootfsIfCached(request.rootfsImage)
            log("create-disk: done: \(r.path) (rootfs \(r.rootfsBytes >> 20) MiB, home \(request.homeGiB) GiB)")
            exit(0)
        } catch is DiskCreator.Cancelled {
            log("create-disk: cancelled")
            exit(130)
        } catch {
            log("create-disk: error: \(error)")
            exit(1)
        }
    }

    /// `steamac-vm --reimage-rootfs DISK [--rootfs IMAGE]`: replace the rootfs partition (p1)
    /// with a new rootfs image, keeping the home partition (p2). The VM must be stopped.
    static func reimage(_ o: Options) -> Never {
        guard let rootfs = resolveRootfs(o) else {
            log("reimage-rootfs: no rootfs image found (build it with scripts/debian/build.sh or pass --rootfs IMAGE)")
            exit(2)
        }
        do {
            try DiskCreator.reimageRootfs(disk: o.reimageRootfs!, rootfsImage: rootfs) { f in
                let pct = Int(f * 100)
                if pct % 10 == 0 { log("reimage-rootfs: \(pct)%") }
            }
            GuestAssets.discardRootfsIfCached(rootfs)
            log("reimage-rootfs: done: \(o.reimageRootfs!) (home kept)")
            exit(0)
        } catch {
            log("reimage-rootfs: error: \(error)")
            exit(1)
        }
    }
}
