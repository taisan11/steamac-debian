import AppKit
import CoreGraphics
import SwiftUI

/// The Report a Problem sheet (Report.swift collects; nothing is uploaded). Opened from Help / the
/// app menu, Settings > General, the stall card's "Report…" link and the offer after an unexpected
/// VM exit (CrashOffer, supervisor process); the control FIFO drives it in tests (ReportControl).
@MainActor
final class ReportModel: ObservableObject {
    enum Phase: Equatable { case editing, working, saved(String) }

    @Published var text = ""
    @Published var choices = ReportChoices()
    @Published private(set) var phase = Phase.editing
    @Published private(set) var status = ""
    let context: ReportContext
    var onClose: ((_ saved: Bool) -> Void)?
    private(set) var bundle: ReportBundle?
    private var task: Task<Void, Never>?

    init(context: ReportContext) {
        self.context = context
    }

    var hasWindow: Bool { context.captureScreenshot != nil }
    var savedPath: String { bundle.map { ($0.dir as NSString).abbreviatingWithTildeInPath } ?? "" }

    // MARK: actions

    /// Collect the checked items and keep the report folder on disk (shown in Finder).
    func save() {
        guard phase == .editing else { return }
        task = Task {
            guard let b = await ensureBundle() else { return }
            b.writeReport(description: text.trimmingCharacters(in: .whitespacesAndNewlines))
            phase = .saved(b.dir)
            log("report: saved \(b.dir)")
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: b.dir)])
        }
    }

    func reveal() {
        if let b = bundle { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: b.dir)]) }
    }

    /// Cancel / Close / Done. A saved report stays on disk; anything else collected is removed.
    func close() {
        task?.cancel()
        var saved = false
        switch phase {
        case .saved: saved = true
        default: bundle?.delete()
        }
        log("report: dialog closed" + (saved ? " (report kept in \(bundle!.dir))" : ""))
        onClose?(saved)
    }

    private func ensureBundle() async -> ReportBundle? {
        if let b = bundle, b.choices == choices, FileManager.default.fileExists(atPath: b.dir) { return b }
        bundle?.delete()
        bundle = nil
        phase = .working
        do {
            let b = try await ReportBundle.collect(context: context, choices: choices) { [weak self] s in self?.status = s }
            if Task.isCancelled { b.delete(); return nil }
            bundle = b
            return b
        } catch {
            phase = .editing
            status = String(localized: "Cannot create the report folder: \(error.localizedDescription)")
            return nil
        }
    }
}

struct ReportView: View {
    @ObservedObject var model: ReportModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch model.phase {
            case .saved: saved
            case .editing, .working: form
            }
        }
        .padding(20)
        .frame(width: 540, alignment: .leading)
    }

    private func header(_ symbol: String, _ color: Color, _ title: LocalizedStringResource, _ detail: String?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title3.weight(.semibold))
                if let detail {
                    Text(verbatim: detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var working: Bool { model.phase == .working }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("exclamationmark.bubble.fill", .accentColor, "Report a Problem",
                   String(localized: "Describe what went wrong. The report is saved on this Mac so you can attach it to a GitHub issue yourself. Nothing is uploaded by the app."))
            VStack(alignment: .leading, spacing: 4) {
                Text("What happened?").font(.callout.weight(.medium))
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $model.text)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .frame(height: 110)
                        .background(Color(nsColor: .textBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.4)))
                    if model.text.isEmpty {
                        Text("What you did, what you expected and what happened instead (game, settings, since when)…")
                            .foregroundStyle(.tertiary).padding(.horizontal, 9).padding(.vertical, 4).allowsHitTesting(false)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                check($model.choices.launcherLogs, "Include launcher logs",
                      String(localized: "This session's launcher, libkrun, virglrenderer and KosmicKrisp messages and perf/stall lines (last ~2 MB; home folder paths shortened to ~, your user and computer names removed)."))
                check($model.choices.guestLogs, "Include guest logs (system journal, Steam/Proton logs)",
                      model.context.guest != nil
                        ? String(localized: "The guest console, this boot's system journal, coredumps, dmesg, Steam client logs and Proton logs. Steam IDs, account names and email addresses are removed where recognisable.")
                        : String(localized: "The guest is not running: only its console log of this session is included."))
                check($model.choices.screenshot, "Include a screenshot of the VM window",
                      model.hasWindow ? String(localized: "Off by default: the picture may show your Steam account name, friends or other personal information.")
                                      : String(localized: "No VM window is open."))
                    .disabled(!model.hasWindow)
            }
            .disabled(working)
            Text("Always included: app, macOS and library versions, Mac model, GPU, disk sizes and the launcher settings (never passwords or Keychain items).")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if working {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(verbatim: model.status).font(.callout).foregroundStyle(.secondary)
                }
            } else if !model.status.isEmpty {
                Text(verbatim: model.status).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.close() }
                    .keyboardShortcut(.cancelAction)
                Button("Save Report") { model.save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(working)
            }
        }
    }

    private func check(_ on: Binding<Bool>, _ title: LocalizedStringResource, _ detail: String) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(verbatim: detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.checkbox)
    }

    private var saved: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("checkmark.circle.fill", .green, "Report saved", nil)
            if !model.savedPath.isEmpty {
                Text("The report folder is at \(model.savedPath). Attach it to a GitHub issue if you want the developers to look into the problem.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            HStack {
                Button("Reveal in Finder") { model.reveal() }.disabled(model.savedPath.isEmpty)
                Spacer()
                Button("Done") { model.close() }.keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// The sheet on a window (one at a time per process).
@MainActor
final class ReportSheet {
    private static var current: ReportSheet?
    let window: NSWindow
    let model: ReportModel
    private weak var parent: NSWindow?

    private init(window: NSWindow, model: ReportModel, parent: NSWindow) {
        self.window = window
        self.model = model
        self.parent = parent
    }

    static var model: ReportModel? { current?.model }
    static var sheetWindow: NSWindow? { current?.window }

    /// `onClose(saved)` runs after the sheet is gone.
    @discardableResult
    static func present(on parent: NSWindow, context: ReportContext, onClose: ((Bool) -> Void)? = nil) -> ReportModel {
        if let c = current {
            c.window.makeKeyAndOrderFront(nil)
            return c.model
        }
        let model = ReportModel(context: context)
        let host = NSHostingController(rootView: ReportView(model: model))
        host.sizingOptions = [.preferredContentSize]
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled]
        w.title = String(localized: "Report a Problem")
        let sheet = ReportSheet(window: w, model: model, parent: parent)
        model.onClose = { [weak sheet] saved in
            sheet?.dismiss()
            onClose?(saved)
        }
        current = sheet
        NSApp.activate()
        parent.makeKeyAndOrderFront(nil)
        parent.beginSheet(w)
        log("report: dialog opened (\(context.origin))")
        return model
    }

    private func dismiss() {
        if let parent { parent.endSheet(window) }
        window.orderOut(nil)
        if ReportSheet.current === self { ReportSheet.current = nil }
    }
}

// MARK: - after an unexpected VM exit (supervisor)

/// Supervisor, after the VM process ended unexpectedly: a small non-modal window "<app> stopped
/// unexpectedly" with Report… (the sheet, without a guest or screenshot) and Close; returns once
/// it is closed. STEAMAC_REPORT_DUMP=<dir> (tests): PNGs of the window and the sheet, then it
/// closes by itself.
@MainActor
enum CrashOffer {
    nonisolated static let dumpEnv = "STEAMAC_REPORT_DUMP"
    private static var window: NSWindow?
    private static let delegate = OfferDelegate()

    /// Not for headless runs.
    nonisolated static func wanted(_ o: Options) -> Bool {
        !o.headless
    }

    static func run(status: Int32, options: Options, runDir: String, cancelled: () -> Bool) {
        guard !cancelled() else { return }
        // The supervisor hasn't connected to AppKit. Its initial registration can abort if
        // the login session is already gone, for example during logout. Probe Quartz first.
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session["kCGSessionLoginDoneKey"] as? Bool == true else {
            log("report: skipping crash offer: no logged-in Quartz session")
            return
        }
        var onlineDisplays: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &onlineDisplays) == .success else {
            log("report: skipping crash offer: WindowServer unavailable")
            return
        }
        guard !cancelled() else { return }
        let app = NSApplication.shared
        guard app.setActivationPolicy(.regular) || app.activationPolicy() != .prohibited else {
            log("report: skipping crash offer: application cannot show windows")
            return
        }
        let summary = VMExit.exitSummary(status: status)
        log("report: offering a problem report (\(summary))")
        app.delegate = delegate
        MainMenu.installMinimal()
        let context = ReportContext(origin: "crash", options: options, runDir: runDir, exitSummary: summary)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 150), styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.title = "FX Steam Launcher"
        w.isReleasedWhenClosed = false
        w.delegate = delegate
        let view = OfferView(summary: VMExit.localizedExitSummary(status: status), report: {
            ReportSheet.present(on: w, context: context) { _ in w.close() }
        }, close: { w.close() })
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        w.setContentSize(host.fittingSize)
        w.contentView = host
        window = w
        w.center()
        app.activate()
        w.makeKeyAndOrderFront(nil)
        if let dir = ProcessInfo.processInfo.environment[dumpEnv] { selfTest(dir: dir, window: w, context: context) }
        app.run()
        window = nil
        log("report: crash offer closed")
    }

    /// Supervisor signal (Ctrl+C in the terminal): close the offer.
    static func dismiss() { window?.close() }

    fileprivate static func stop() {
        NSApp.stop(nil)
        // stop() takes effect after the next event.
        if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(e, atStart: false)
        }
    }

    private static func selfTest(dir: String, window w: NSWindow, context: ReportContext) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            ReportControl.dump(w, to: dir + "/crash-offer.png")
            let model = ReportSheet.present(on: w, context: context)
            try? await Task.sleep(for: .seconds(1.5))
            if let s = ReportSheet.sheetWindow { ReportControl.dump(s, to: dir + "/crash-offer-report.png") }
            model.close()
            w.close()
        }
    }

    private struct OfferView: View {
        let summary: String
        let report: () -> Void
        let close: () -> Void

        var body: some View {
            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 8) {
                    Text("FX Steam Launcher stopped unexpectedly").font(.headline)
                    Text("The virtual machine ended without being asked to (\(summary)).")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Text("Save a report with the logs of this session to attach to an issue.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        Button("Close", action: close).keyboardShortcut(.cancelAction)
                        Button("Report…", action: report).keyboardShortcut(.defaultAction)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(20)
            .frame(width: 460, alignment: .leading)
        }
    }

    private final class OfferDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            guard (notification.object as? NSWindow) === CrashOffer.window else { return }
            DispatchQueue.main.async { CrashOffer.stop() }
        }

        /// Quit (Cmd+Q): end the offer; the supervisor then cleans up and exits.
        func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
            CrashOffer.window?.close()
            return .terminateCancel
        }
    }
}

// MARK: - control FIFO

/// `--control-fifo` commands (VM process):
///   report open                         the sheet over the VM window
///   report fill TEXT…                   description
///   report include launcher|steamos|screenshot on|off
///   report save                         collect and save the report folder
///   report close
///   report dump PATH                    PNG of the sheet
@MainActor
enum ReportControl {
    /// Opens the sheet (main.swift).
    static var open: (() -> Void)?

    static func handle(_ args: [String]) {
        guard let verb = args.first else { return }
        if verb == "open" { open?(); return }
        guard let model = ReportSheet.model else { log("control: report: no dialog open"); return }
        switch verb {
        case "fill":
            model.text = args.dropFirst().joined(separator: " ")
        case "include":
            guard args.count == 3 else { break }
            let on = args[2] == "on"
            switch args[1] {
            case "launcher": model.choices.launcherLogs = on
            case "steamos": model.choices.guestLogs = on
            case "screenshot": model.choices.screenshot = on
            default: log("control: report include: launcher, steamos or screenshot")
            }
        case "save", "preview": model.save()
        case "close": model.close()
        case "dump":
            if let w = ReportSheet.sheetWindow { dump(w, to: args.count > 1 ? args[1] : "report.png") }
        default: log("control: unknown report command")
        }
    }

    static func dump(_ window: NSWindow, to path: String) {
        guard let rep = SettingsWindowController.snapshot(window), let png = rep.representation(using: .png, properties: [:]) else {
            log("report: dump of \(path) failed")
            return
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            log("report: window dumped to \(path)")
        } catch {
            log("report: dump of \(path) failed: \(error)")
        }
    }
}
