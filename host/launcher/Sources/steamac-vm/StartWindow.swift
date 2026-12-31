import AppKit
import SwiftUI

/// The window shown when the app starts: SteamOS boots only after the Start button is pressed.
private struct StartView: View {
    let onStart: () -> Void
    let onSettings: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Text(verbatim: "FX Steam Launcher").font(.title2.weight(.semibold))
            Button("Start SteamOS", action: onStart)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
            HStack(spacing: 12) {
                Button("Settings…", action: onSettings)
                Button("Quit FX Steam Launcher") { NSApp.terminate(nil) }
            }
        }
        .padding(28)
        .frame(width: 380)
    }
}

final class StartWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    var onCloseRequest: (() -> Void)?

    init(onStart: @escaping () -> Void, onSettings: @escaping () -> Void) {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 180),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "FX Steam Launcher"
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: StartView(onStart: onStart, onSettings: onSettings))
        w.center()
        window = w
        super.init()
        w.delegate = self
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func dismiss() {
        onCloseRequest = nil
        window.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        onCloseRequest?()
        return false
    }
}
