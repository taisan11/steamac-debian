import Foundation
import Security

/// Build identity of this launcher (release name, build kind).
enum BuildInfo {
    /// What kind of build this is.
    enum BuildKind: String {
        /// Developer ID signed by the recorded team and notarized.
        case release
        /// Any other .app (ad-hoc or third-party builds).
        case sourceBuild = "source-build"
        /// The dev launcher work/out/steamac-vm (not a bundle).
        case development
    }

    /// CFBundleShortVersionString of the running binary (or bundle).
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var releaseName: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "0"
        let commit = info["SteamacGitCommit"] as? String ?? "unknown"
        return "\(LauncherSettings.defaultDomain)@\(version)+\(commit)"
    }

    static let buildKind: BuildKind = {
        guard AppBundle.releaseDefaults else { return .development }
        guard let team = Bundle.main.object(forInfoDictionaryKey: "SteamacDistTeamID") as? String,
              signedByDeveloperID(team: team) else { return .sourceBuild }
        return .release
    }()

    /// The running code's signature is valid and a Developer ID Application certificate of `team`
    /// signed it. Ad-hoc re-signing drops the team.
    private static func signedByDeveloperID(team: String) -> Bool {
        guard team.count == 10, team.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else { return false }
        let text = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(team)\""
        var code: SecCode?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }
}
