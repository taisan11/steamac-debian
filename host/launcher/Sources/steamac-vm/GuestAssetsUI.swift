import AppKit
import Foundation

/// Modal progress window for downloading the guest components (Image, debian-rootfs.img,
/// gvproxy) from GitHub before the first launch or when the cache is missing.
enum GuestAssetsUI {
    /// Ensure the components the app needs for this launch, showing progress and allowing retry.
    /// Called from the supervisor before it spawns the VM process. Returns false if cancelled.
    @MainActor
    static func downloadNeeded() -> Bool {
        let needed = GuestAssets.neededForLaunch()
        guard !needed.isEmpty else { return true }
        log("guest-assets: downloading \(needed.map(\.rawValue).joined(separator: ", ")) from GitHub")
        return download(needed)
    }

    @MainActor
    static func download(_ assets: [GuestAssets.Asset]) -> Bool {
        guard !assets.isEmpty else { return true }
        let app = NSApplication.shared
        let previousPolicy = app.activationPolicy()
        _ = app.setActivationPolicy(.regular)
        if app.mainMenu == nil { MainMenu.installMinimal() }
        NSApp.activate(ignoringOtherApps: true)
        defer { _ = app.setActivationPolicy(previousPolicy) }
        while true {
            let controller = GuestAssetsProgressController(assets: assets)
            switch controller.run() {
            case .success:
                return true
            case .cancelled:
                return false
            case .failed(let message):
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = String(localized: "Could not download the SteamOS components")
                alert.informativeText = message
                alert.addButton(withTitle: String(localized: "Retry"))
                alert.addButton(withTitle: String(localized: "Cancel"))
                if alert.runModal() != .alertFirstButtonReturn { return false }
            }
        }
    }
}

final class GuestAssetsProgressController: NSObject {
    enum Outcome { case success, cancelled, failed(String) }

    private let assets: [GuestAssets.Asset]
    private let window: NSWindow
    private let titleLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()
    private let cancelButton = NSButton(title: String(localized: "Cancel"), target: nil, action: nil)
    private let job = GuestAssets.Job()
    private var outcome: Outcome?

    init(assets: [GuestAssets.Asset]) {
        self.assets = assets
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 160),
                          styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        window.title = "FX Steam Launcher"
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 480, height: 160))
        window.contentView = content

        titleLabel.frame = NSRect(x: 20, y: 112, width: 440, height: 22)
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.stringValue = GuestAssets.title(for: .preparing)
        content.addSubview(titleLabel)

        statusLabel.frame = NSRect(x: 20, y: 86, width: 440, height: 18)
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle
        content.addSubview(statusLabel)

        bar.frame = NSRect(x: 20, y: 58, width: 440, height: 16)
        bar.style = .bar
        bar.isIndeterminate = true
        bar.minValue = 0
        bar.maxValue = 100
        content.addSubview(bar)

        cancelButton.frame = NSRect(x: 370, y: 16, width: 90, height: 30)
        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed)
        content.addSubview(cancelButton)
    }

    @objc private func cancelPressed() {
        cancelButton.isEnabled = false
        statusLabel.stringValue = String(localized: "Cancelling…")
        job.cancel()
    }

    func run() -> Outcome {
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        let assets = self.assets
        let job = self.job
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try GuestAssets.ensure(assets, job: job) { status in
                    DispatchQueue.main.async { [weak self] in self?.update(status) }
                }
                DispatchQueue.main.async { [weak self] in self?.finish(.success) }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    if error is GuestAssets.Cancelled || job.isCancelled {
                        self?.finish(.cancelled)
                    } else {
                        log("guest-assets: download failed: \(error)")
                        self?.finish(.failed(GuestAssets.userMessage(for: error)))
                    }
                }
            }
        }
        NSApp.runModal(for: window)
        window.orderOut(nil)
        return outcome ?? .cancelled
    }

    private func update(_ status: GuestAssets.Status) {
        titleLabel.stringValue = GuestAssets.title(for: status.phase)
        statusLabel.stringValue = status.detail
        if let fraction = status.fraction {
            if bar.isIndeterminate { bar.stopAnimation(nil) }
            bar.isIndeterminate = false
            bar.doubleValue = max(0, min(100, fraction * 100))
        } else if !bar.isIndeterminate {
            bar.isIndeterminate = true
            bar.startAnimation(nil)
        }
    }

    private func finish(_ result: Outcome) {
        outcome = result
        NSApp.stopModal(withCode: .OK)
    }
}
