import AppKit
import Combine
import Foundation
import SwiftUI

extension GuestGraphicsPath {
    var name: String {
        switch self {
        case .vulkan: return "Vulkan"
        case .dxmt: return "DXMT"
        case .gptk: return "GPTK"
        }
    }

    var symbol: String {
        switch self {
        case .vulkan: return "cube"
        case .dxmt: return "bolt.fill"
        case .gptk: return "hammer.fill"
        }
    }

    func displayName(driver: LauncherSettings.VulkanDriver) -> String {
        switch self {
        case .vulkan: return "Vulkan · " + driver.name
        case .dxmt: return name
        case .gptk: return "GPTK (D3DMetal)"
        }
    }
}

/// Host-only driver choice is deliberately absent from the guest payload.
struct GameProfile: Codable, Equatable {
    var gfx: String?
    var driver: String?
    var env = ""
    var frameGeneration: Bool?
    var isDefault: Bool { gfx == nil && driver == nil && env.isEmpty && frameGeneration == nil }

    init(gfx: String? = nil, driver: String? = nil, env: String = "", frameGeneration: Bool? = nil) {
        self.gfx = gfx
        self.driver = driver
        self.env = env
        self.frameGeneration = frameGeneration
    }
    /// Every field is optional in the stored JSON: a profile without launch words (or written by
    /// hand, `defaults write … profile.<appid>`) must not be dropped.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gfx = try c.decodeIfPresent(String.self, forKey: .gfx)
        driver = try c.decodeIfPresent(String.self, forKey: .driver)
        env = try c.decodeIfPresent(String.self, forKey: .env) ?? ""
        frameGeneration = try c.decodeIfPresent(Bool.self, forKey: .frameGeneration)
    }

    private static let word = try! NSRegularExpression(pattern: "^(VKD3D|DXVK|PROTON|WINE|MESA|RADV|VK|DXMT|MTL|STEAMAC)_[A-Z0-9_]*=[A-Za-z0-9_.,:;+-]*$")
    static func validWord(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return word.firstMatch(in: text, range: range)?.range == range
    }
    static func validEnv(_ text: String) -> Bool {
        text.count <= 256 && text.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ") == text
            && text.split(separator: " ").allSatisfy { validWord(String($0)) }
    }
    /// Matches the service's allowlist, last assignment wins; reports never include rejected words.
    static func sanitizedEnv(_ text: String) -> String {
        var values: [String: String] = [:]
        for word in text.split(separator: " ") where validWord(String(word)) {
            let name = String(word.prefix { $0 != "=" })
            values[name] = String(word)
        }
        var result = ""
        for key in values.keys.sorted() {
            let next = result.isEmpty ? values[key]! : result + " " + values[key]!
            if next.count <= 256 { result = next }
        }
        return result
    }

    var summary: String {
        let graphics: String
        switch gfx {
        case "vulkan": graphics = "Vulkan"
        case "gptk": graphics = "GPTK (D3DMetal)"
        default: graphics = "DXMT"
        }
        return ([graphics] + (env.isEmpty ? [] : [env])).joined(separator: " · ")
    }

    static let securityText = String(localized: "Windows games use DXMT by default: their D3D11 and D3D10 draw through DXMT directly with the Mac's Metal using native ARM64EC Proton when installed, or Proton 10.0 (x86-64) otherwise. Choose Vulkan per game when DXMT does not work for it. DXMT has compatibility gaps, including no D3D11 stream output. Security risk: programs in the guest can run code on the Mac with your user's rights. The executor runs inside the VM process and trusts the guest; a fault can stop the VM.")
    static func selfCheck() -> [String] {
        var failures: [String] = []
        if sanitizedEnv("DXVK_A=1 PROTON_B=2 DXVK_A=3 BAD=secret WINE_X=$(id)") != "DXVK_A=3 PROTON_B=2" { failures.append("profiles: env canonicalization") }
        for value in ["PATH=/tmp", "DXVK_A=$(id)", "DXVK_A=1\nWINE_B=2", String(repeating: "A", count: 257)] {
            if validEnv(value) { failures.append("profiles: accepted invalid env") }
        }
        if !validEnv("VKD3D_CONFIG=dxr;dxr11 MTL_HUD_ENABLED=1") || !validEnv("") { failures.append("profiles: valid env rejected") }
        let progress = BootProgress()
        var event: GuestGameEvent?
        progress.onGameEvent = { event = $0 }
        let paths: [(String, GuestGraphicsPath)] = [("dxmt", .dxmt), ("vulkan", .vulkan), ("gptk", .gptk)]
        for (wire, path) in paths {
            progress.guestLine("game-gfx 42 \(wire)")
            if event != .gfx(appid: 42, path: path) { failures.append("profiles: game-gfx parsing for \(wire)") }
        }
        progress.guestLine("game-gfx 42 future-path")
        if event != .gfx(appid: 42, path: nil) { failures.append("profiles: unknown graphics path was not invalidated") }
        return failures
    }
}

/// One boot's profile synchronization and user-approved restart offers.
final class GameProfileController {
    private let settings: LauncherSettings
    private let port: ProgressPort
    private let options: Options
    private let window: () -> NSWindow?
    private let restart: () -> Void
    private var subscription: AnyCancellable?
    private var agentUp = false
    private var promptedPayload: String?
    private var prompt: NSPanel?

    init(settings: LauncherSettings, progress: BootProgress, port: ProgressPort, options: Options,
         window: @escaping () -> NSWindow?, restart: @escaping () -> Void) {
        self.settings = settings; self.port = port; self.options = options; self.window = window; self.restart = restart
        let alive = progress.onAlive
        progress.onAlive = { [weak self] ms, load in alive?(ms, load); self?.connected() }
        let ready = progress.onReady
        progress.onReady = { [weak self] in
            ready?(); self?.connected()
            if let self, let id = Supervisor.profileLaunchAppID { _ = self.port.send("launch \(id)") }
        }
        progress.onProfilesOK = { [weak self] hash, pending in self?.acknowledged(hash, pending: pending) }
        subscription = settings.$profiles.dropFirst().debounce(for: .milliseconds(350), scheduler: DispatchQueue.main).sink { [weak self] _ in self?.send() }
    }

    private func connected() {
        guard !agentUp else { return }
        agentUp = true
        send()
    }
    private func send() {
        guard agentUp else { return }
        struct Payload: Encodable {
            struct Profile: Encodable { let gfx: String?; let env: String? }
            let v = 1
            let games: [String: Profile]
        }
        let games = settings.profiles.reduce(into: [String: Payload.Profile]()) { result, entry in
            let env = GameProfile.sanitizedEnv(entry.value.env)
            if entry.value.gfx != nil || !env.isEmpty { result[String(entry.key)] = .init(gfx: entry.value.gfx, env: env.isEmpty ? nil : env) }
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(Payload(games: games)) else { return }
        port.send("profiles " + data.base64EncodedString())
    }
    private func acknowledged(_ hash: String, pending: Bool) {
        guard pending, hash != promptedPayload, prompt == nil, window() != nil else { return }
        promptedPayload = hash
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 130),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.title = String(localized: "Game profiles")
        panel.contentView = NSHostingView(rootView: VStack(alignment: .leading, spacing: 18) {
            Text("Restart Steam to apply the game profiles?").font(.headline)
            HStack {
                Spacer()
                Button("Later") { [weak self] in self?.prompt?.close(); self?.prompt = nil }
                Button("Restart Steam") { [weak self] in
                    _ = self?.port.send("restart-steam")
                    self?.prompt?.close(); self?.prompt = nil
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(20))
        prompt = panel
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }
}
