import AppKit
import Foundation

/// The `fx.url` virtio-console port: a browser request from inside SteamOS is forwarded to
/// `/usr/local/bin/steamac-open-url` in the guest and opened in the Mac's default browser.
final class OpenURLPort {
    static let name = "fx.url"
    /// Handed to libkrun: guest -> host data is written here.
    let guestOutputFd: Int32
    /// Handed to libkrun: host -> guest data is read from here (unused by this port).
    let guestInputFd: Int32
    private let readFd: Int32
    /// Keeps the host -> guest pipe alive even though the host never writes to it.
    private let inputWriteFd: Int32

    init() throws {
        var out: [Int32] = [0, 0], inp: [Int32] = [0, 0]
        guard pipe(&out) == 0, pipe(&inp) == 0 else {
            throw OptionError("pipe: \(String(cString: strerror(errno)))")
        }
        readFd = out[0]; guestOutputFd = out[1]
        guestInputFd = inp[0]; inputWriteFd = inp[1]
        for fd in out + inp { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
    }

    /// --selftest-settings: only http(s) links with a host are accepted.
    static func selfCheck() -> [String] {
        var failures: [String] = []
        for good in ["http://example.com", "https://steamcommunity.com/app/570?x=1"] where browserURL(good) == nil {
            failures.append("open-url: rejected \(good)")
        }
        for bad in ["", "file:///etc/passwd", "javascript:alert(1)", "https://", "not a url", "https://example.com/\nfile:///x"] where browserURL(bad) != nil {
            failures.append("open-url: accepted \(bad)")
        }
        return failures
    }

    /// Only http(s) links may be opened on the Mac; anything else is ignored.
    static func browserURL(_ text: String) -> URL? {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.count <= 8192,
              !line.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f || $0.properties.isWhitespace }),
              let url = URL(string: line),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// Reader thread: every complete line goes to `handler` on the main queue.
    func start(_ handler: @escaping (String) -> Void) {
        let t = Thread { [readFd] in
            var splitter = LineSplitter()
            var buf = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = Darwin.read(readFd, &buf, buf.count)
                if n < 0 && errno == EINTR { continue }
                if n <= 0 { break }
                buf.withUnsafeBytes { p in
                    splitter.feed(UnsafeRawBufferPointer(rebasing: p[0..<n])) { line in
                        DispatchQueue.main.async { handler(line) }
                    }
                }
            }
        }
        t.name = "fx.url"
        t.start()
    }
}

func openGuestURL(_ raw: String) {
    guard let url = OpenURLPort.browserURL(raw) else {
        log("open-url: ignored invalid or non-http link")
        return
    }
    log("open-url: \(url.scheme ?? "?")://\(url.host ?? "")\(url.path) -> Mac browser")
    if !NSWorkspace.shared.open(url) {
        log("open-url: macOS could not open the link")
    }
}
