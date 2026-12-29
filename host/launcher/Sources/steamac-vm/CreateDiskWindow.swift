import AppKit
import SwiftUI

/// Create a steamac-debian disk (rootfs partition + home partition). Phase 3: a plain form;
/// Phase 6 simplifies the first-run and download UI further.
final class CreateDiskModel: ObservableObject {
    let settings: LauncherSettings
    let firstRun: Bool
    @Published var path: String
    @Published var homeGiB: Int
    @Published var rootfsPath: String
    @Published var status: DiskCreator.Status?
    @Published var error: String?
    @Published var running = false
    @Published private(set) var result: DiskCreator.Result?
    var onFinish: ((DiskCreator.Result) -> Void)?
    private var creator: DiskCreator?
    private var assetJob: GuestAssets.Job?

    init(settings: LauncherSettings, firstRun: Bool = false) {
        self.settings = settings
        self.firstRun = firstRun
        path = DiskCreator.defaultPath
        homeGiB = DiskLayout.defaultHomeGiB
        rootfsPath = DiskCreator.defaultRootfsImage
            ?? (AppBundle.resources != nil ? GuestAssets.rootfsPath : "")
    }

    /// First free "<name>-N.<ext>" when `p` already exists.
    static func freePath(_ p: String) -> String {
        guard FileManager.default.fileExists(atPath: p) else { return p }
        let ns = p as NSString
        let base = ns.deletingPathExtension, ext = ns.pathExtension
        for i in 2...999 {
            let candidate = ext.isEmpty ? "\(base)-\(i)" : "\(base)-\(i).\(ext)"
            if !FileManager.default.fileExists(atPath: candidate) { return candidate }
        }
        return p
    }

    var rootfsExists: Bool { !rootfsPath.isEmpty && FileManager.default.fileExists(atPath: rootfsPath) }
    /// In the app bundle the default cache path may be filled by downloading it from GitHub.
    var needsRootfsDownload: Bool {
        !rootfsExists && AppBundle.resources != nil && rootfsPath == GuestAssets.rootfsPath
    }
    var rootfsReady: Bool { rootfsExists || needsRootfsDownload }
    var canStart: Bool { !running && !path.isEmpty && rootfsReady && (8...4096).contains(homeGiB) }

    func start() {
        guard canStart else { return }
        error = nil
        running = true
        let download = needsRootfsDownload
        let c = DiskCreator()
        creator = c
        c.onStatus = { [weak self] s in
            var shown = s
            // Reserve the first 35% of the bar for the optional rootfs download.
            if download { shown.fraction = 0.35 + 0.65 * s.fraction }
            DispatchQueue.main.async { self?.status = shown }
        }
        let request = DiskCreator.Request(path: path, homeGiB: homeGiB, rootfsImage: rootfsPath)
        let job = GuestAssets.Job()
        assetJob = job
        log("create-disk (UI): \(request.path) home \(request.homeGiB) GiB, rootfs \(request.rootfsImage)"
            + (download ? " (download from GitHub)" : ""))
        Thread {
            let outcome: Result<DiskCreator.Result, Error>
            do {
                if download {
                    try GuestAssets.ensure([.rootfs], job: job) { s in
                        let title = GuestAssets.title(for: s.phase)
                        let detail = s.detail
                        let fraction = (s.fraction ?? 0) * 0.35
                        DispatchQueue.main.async { [weak self] in
                            self?.status = DiskCreator.Status(title: title, detail: detail,
                                                              localizedTitle: title, localizedDetail: detail,
                                                              fraction: fraction, stage: "download")
                        }
                    }
                }
                let done = try c.run(request)
                GuestAssets.discardRootfsIfCached(request.rootfsImage)
                outcome = .success(done)
            } catch { outcome = .failure(error) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.running = false
                self.creator = nil
                self.assetJob = nil
                switch outcome {
                case .success(let r):
                    log("create-disk (UI): done: \(r.path)")
                    self.result = r
                    self.onFinish?(r)
                case .failure(let e as DiskCreator.Cancelled):
                    log("create-disk (UI): \(e)")
                case .failure(let e as GuestAssets.Cancelled):
                    log("create-disk (UI): \(e)")
                case .failure(let e):
                    log("create-disk (UI): error: \(e)")
                    self.error = GuestAssets.userMessage(for: e)
                }
            }
        }.start()
    }

    func cancel() {
        assetJob?.cancel()
        creator?.cancel()
    }

    /// --selftest-settings: the progress bar never goes back across the creator stages.
    static func phaseSelfCheck() -> [String] {
        var last = -1.0
        let stages: [(String, Double)] = [("write", 0), ("write", 1), ("rootfs", 0), ("rootfs", 0.5),
                                          ("rootfs", 1), ("finish", 1)]
        for (stage, f) in stages {
            let v = DiskCreator.overallFraction(stage: stage, f)
            if v < last { return ["setup assistant: progress went back at \(stage) \(f): \(last) -> \(v)"] }
            last = v
        }
        return last == 1 ? [] : ["setup assistant: progress ends at \(last), not 1"]
    }
}

struct CreateDiskView: View {
    @ObservedObject var model: CreateDiskModel
    let chooseExisting: () -> Void
    let close: () -> Void
    let startSteamOS: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.firstRun ? "Create a Steam disk" : "Create Disk")
                .font(.title3.weight(.semibold))
            if model.result != nil {
                Text("The disk is ready.").font(.callout)
                HStack {
                    Spacer()
                    if model.firstRun {
                        Button("Quit") { close() }
                        Button("Start") { startSteamOS() }.keyboardShortcut(.defaultAction)
                    } else {
                        Button("Done") { close() }.keyboardShortcut(.defaultAction)
                    }
                }
            } else {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        Text("Disk image")
                        TextField("Path", text: $model.path).frame(width: 320)
                        Button("Choose…") { chooseDiskPath() }
                    }
                    GridRow {
                        Text("Home size (GiB)")
                        TextField("64", value: $model.homeGiB, format: .number).frame(width: 80)
                    }
                    GridRow {
                        Text("Root filesystem")
                        Text(model.rootfsExists
                             ? (model.rootfsPath as NSString).abbreviatingWithTildeInPath
                             : (model.needsRootfsDownload
                                ? String(localized: "Will be downloaded from GitHub when you click Create")
                                : "Not found — run scripts/debian/build.sh or choose a debian-rootfs.img"))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Button("Choose…") { chooseRootfs() }
                    }
                }
                .disabled(model.running)
                if model.running, let s = model.status {
                    ProgressView(value: s.fraction) { Text(s.title).font(.callout) }
                    Text(s.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if let error = model.error {
                    Text(error).foregroundStyle(.red).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("Use Existing Disk…") { chooseExisting() }.disabled(model.running)
                    Spacer()
                    Button("Cancel") {
                        if model.running { model.cancel() } else { close() }
                    }.keyboardShortcut(.cancelAction)
                    Button("Create") { model.start() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!model.canStart)
                }
            }
        }
        .padding(20)
        .frame(width: 620, alignment: .leading)
    }

    private func chooseDiskPath() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "debian.img"
        panel.message = String(localized: "Where to save the new disk image")
        if panel.runModal() == .OK, let url = panel.url { model.path = url.path }
    }

    private func chooseRootfs() {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Choose debian-rootfs.img")
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { model.rootfsPath = url.path }
    }
}

final class CreateDiskWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    let model: CreateDiskModel
    private var modal = false
    private var chosenPath: String?
    private static var current: CreateDiskWindowController?
    static var visibleWindow: NSWindow? { current?.window }

    init(settings: LauncherSettings, firstRun: Bool = false) {
        model = CreateDiskModel(settings: settings, firstRun: firstRun)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 340),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = firstRun ? String(localized: "Create a Steam disk") : String(localized: "Create Disk")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: CreateDiskView(
            model: model,
            chooseExisting: { [weak self] in self?.chooseExisting() },
            close: { [weak self] in self?.window.performClose(nil) },
            startSteamOS: { NSApp.stopModal(withCode: .OK) }))
    }

    /// First run: blocks until there is a disk (a new one, or an existing image) and returns its
    /// path and whether to start the VM now, or nil when the user quits before there is one.
    static func runFirstRun(settings: LauncherSettings) -> (path: String, start: Bool)? {
        let c = CreateDiskWindowController(settings: settings, firstRun: true)
        c.modal = true
        c.window.center()
        c.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        let code = NSApp.runModal(for: c.window)
        c.window.orderOut(nil)
        return firstRunOutcome(code: code, written: c.model.result?.path, chosen: c.chosenPath)
    }

    static func firstRunOutcome(code: NSApplication.ModalResponse, written: String?,
                                chosen: String?) -> (path: String, start: Bool)? {
        let start = code == .OK
        if let written { return (written, start) }
        guard start, let chosen else { return nil }
        return (chosen, true)
    }

    /// --selftest-settings: closing the window after the disk was written keeps the disk.
    static func firstRunSelfCheck() -> [String] {
        var f: [String] = []
        if firstRunOutcome(code: .cancel, written: "/d.img", chosen: nil).map({ $0 == ("/d.img", false) }) != true {
            f.append("first run: a written disk is lost when the window is closed")
        }
        if firstRunOutcome(code: .OK, written: "/d.img", chosen: nil).map({ $0 == ("/d.img", true) }) != true
            || firstRunOutcome(code: .OK, written: nil, chosen: "/e.img").map({ $0 == ("/e.img", true) }) != true
            || firstRunOutcome(code: .cancel, written: nil, chosen: nil) != nil {
            f.append("first run: start / existing disk / quit outcomes")
        }
        return f
    }

    /// Settings > Advanced: the new disk becomes the configured disk image (next start).
    static func show(settings: LauncherSettings, firstRun: Bool = false) {
        if let c = current {
            c.window.makeKeyAndOrderFront(nil)
            return
        }
        let c = CreateDiskWindowController(settings: settings, firstRun: firstRun)
        c.model.onFinish = { r in settings.diskImage = r.path }
        current = c
        c.window.center()
        c.window.makeKeyAndOrderFront(nil)
    }

    /// --selftest-settings: the open window's model.
    static var visibleModel: CreateDiskModel? { current?.model }

    private func chooseExisting() {
        let panel = NSOpenPanel()
        AppBundle.configureDiskPanel(panel)
        panel.message = String(localized: "Raw disk image (e.g. debian.img). It stays where it is.")
        guard panel.runModal() == .OK, let url = panel.url,
              MainActor.assumeIsolated({ AppBundle.acceptDiskSelection(url.path) }) else { return }
        chosenPath = url.path
        if modal { NSApp.stopModal(withCode: .OK) }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.running else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "Stop creating the disk?")
        alert.informativeText = String(localized: "The partial disk is removed when cancelled.")
        alert.addButton(withTitle: String(localized: "Stop"))
        alert.addButton(withTitle: String(localized: "Continue"))
        if alert.runModal() == .alertFirstButtonReturn { model.cancel() }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        if modal { NSApp.stopModal(withCode: .cancel) }
        if CreateDiskWindowController.current === self { CreateDiskWindowController.current = nil }
    }
}
