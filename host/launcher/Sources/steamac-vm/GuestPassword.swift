import Foundation
import Security

/// Generated SSH password of the guest user, one per disk (Keychain generic password, service
/// `<domain>.guest-password`, account = the disk's GPT GUID). The plaintext is kept so Settings
/// can show it. State in the item's generic attribute: "pending" until the guest applies it,
/// then "applied".
enum GuestPassword {
    enum State: String { case pending, applied }

    private static let service = LauncherSettings.defaultDomain + ".guest-password"
    static let user = "steam"
    /// No 0/O, 1/l/I: readable when typed from the Settings window.
    private static let alphabet = Array("abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func identity(_ gpt: GPT) -> String { gpt.diskGUID.uuidString.lowercased() }

    /// The disk the next start uses (Settings / default), as a Keychain identity.
    static func identity(ofDisk path: String) -> String? { (try? GPT.read(path: path)).map(identity) }

    private static func query(_ disk: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: disk]
    }

    /// Attributes only (no Keychain access prompt for a rebuilt, re-signed launcher).
    static func state(disk: String) -> State? {
        var q = query(disk)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let attrs = out as? [String: Any] else { return nil }
        return (attrs[kSecAttrGeneric as String] as? Data).flatMap { State(rawValue: String(decoding: $0, as: UTF8.self)) } ?? .pending
    }

    static func password(disk: String) -> String? {
        var q = query(disk)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 20 characters, ~117 bits (SecRandomCopyBytes, rejection sampling for a uniform pick).
    static func random() throws -> String {
        var out = ""
        let limit = UInt8(256 - 256 % alphabet.count)
        while out.count < 20 {
            var bytes = [UInt8](repeating: 0, count: 32)
            guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
                throw OptionError("SecRandomCopyBytes failed")
            }
            for b in bytes where b < limit && out.count < 20 { out.append(alphabet[Int(b) % alphabet.count]) }
        }
        return out
    }

    /// New random password for the disk, applied on its next start.
    @discardableResult
    static func generate(disk: String) throws -> String {
        let pw = try random()
        SecItemDelete(query(disk) as CFDictionary)
        var q = query(disk)
        q[kSecValueData as String] = Data(pw.utf8)
        q[kSecAttrGeneric as String] = Data(State.pending.rawValue.utf8)
        q[kSecAttrLabel as String] = "FX Steam Launcher: guest user \(user) (disk \(disk))"
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else {
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
            throw OptionError("Keychain: \(detail)", localized: String(localized: "Keychain: \(detail)"))
        }
        log("config: generated a new guest password for disk \(disk) (Keychain; shown in Settings > Advanced)")
        return pw
    }

    static func markApplied(disk: String) {
        SecItemUpdate(query(disk) as CFDictionary, [kSecAttrGeneric as String: Data(State.applied.rawValue.utf8)] as CFDictionary)
    }
}
