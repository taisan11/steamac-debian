import SwiftUI

/// Settings > Games: per-game profiles (graphics path, launch options). Game statistics and
/// ratings are not collected.
struct ProfilesTab: View {
    @EnvironmentObject var settings: LauncherSettings

    private var games: [LauncherSettings.Game] {
        settings.games.sorted { ($0.name ?? "").localizedCaseInsensitiveCompare($1.name ?? "") == .orderedAscending }
    }

    var body: some View {
        Form {
            Section {
                if games.isEmpty {
                    Text("Games appear here after you play them in Steam.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(games) { game in
                        GameProfileRow(appid: game.appid)
                            .padding(.vertical, 6)
                    }
                }
            } header: {
                Text("Games")
            } footer: {
                Text("Windows games use DXMT by default. Choose Vulkan for a game that does not run with DXMT.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct GameProfileRow: View {
    @EnvironmentObject var settings: LauncherSettings
    let appid: Int
    @State private var env = ""
    @State private var showSecurity = false
    private var profile: GameProfile { settings.profile(for: appid) }
    private func change(_ body: (inout GameProfile) -> Void) {
        var value = profile; body(&value); settings.setProfile(value, for: appid)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: settings.gameName(appid) ?? String(localized: "App \(appid)"))
                Spacer()
                Picker("Graphics", selection: Binding(get: { profile.gfx ?? "" }, set: { value in change { $0.gfx = value.isEmpty ? nil : value } })) {
                    Text("Default (DXMT)").tag("")
                    Text(verbatim: "Vulkan").tag("vulkan")
                    Text(verbatim: "DXMT").tag("dxmt")
                    Text(verbatim: "GPTK (D3DMetal)").tag("gptk")
                }
                .labelsHidden()
                .fixedSize()
            }
            TextField("Launch options", text: $env)
                .textFieldStyle(.roundedBorder)
                .onChange(of: env) { _, value in
                    if GameProfile.validEnv(value) { change { $0.env = value } }
                }
            if !GameProfile.validEnv(env) {
                Text("Use NAME=value words (up to 256 characters). Names must start with VKD3D_, DXVK_, PROTON_, WINE_, MESA_, RADV_, VK_, DXMT_, MTL_ or STEAMAC_; values may contain letters, digits and _.,:;+- only.")
                    .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if profile.gfx == "dxmt" || (profile.gfx == nil && !settings.wmtr) {
                HStack {
                    Text("DXMT is not in effect while Allow DXMT is off.").font(.caption).foregroundStyle(.secondary)
                    Button("Allow DXMT…") { showSecurity = true }
                }
            }
        }
        .onAppear { env = profile.env }
        .alert("Allow DXMT?", isPresented: $showSecurity) {
            Button("Allow DXMT") { settings.wmtr = true }
            Button("Cancel", role: .cancel) {}
        } message: { Text(verbatim: GameProfile.securityText) }
    }
}
