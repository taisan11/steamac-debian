import AppKit
import Carbon
import Combine
import Foundation

/// The Mac's keyboard layouts, sent to the guest as XKB layouts over fx.progress:
/// `keyboard-layout <active index> <layout[(variant)]>...`. The guest's
/// /usr/lib/steamac/steam-keyboard keeps the active layout applied to gamescope's Xwayland
/// (Steam Big Picture and games), and its host side also passes the active layout in the
/// kernel command line (`steamac.xkb=`) for the first boot before the agent connects.
///
/// The keys stay the Mac's physical keys (evdev codes); the layout decides what they type, so
/// a Japanese JIS keyboard types its symbols instead of a US layout's. Sent on every input
/// source change on the Mac, when the guest agent connects, on focus changes, and while the
/// launcher is active the current input source is also polled (the Globe-key change
/// notification can arrive late). Main thread only.
final class KeyboardLayoutSync {
    /// The Mac's built-in/active physical keyboard reports JIS (Apple JIS keyboards):
    /// macOS's ABC input source still types the JIS key positions (its `@` key is at the
    /// US `[` position, `¥` exists, etc.), so the guest needs XKB `jp(OADG109A)`, not `us`.
    static let isJIS: Bool = KBGetLayoutType(Int16(LMGetKbdType())) == kKeyboardJIS

    private let settings: LauncherSettings
    private let send: (String) -> Bool
    private var last: String?
    private var observers: [NSObjectProtocol] = []
    private var subscription: AnyCancellable?
    private var poll: Timer?
    private var currentID = ""
    private var started = false
    private var guestConnected = false

    init(settings: LauncherSettings, send: @escaping (String) -> Bool) {
        self.settings = settings
        self.send = send
    }

    func start() {
        guard !started else { return }
        started = true
        let dnc = DistributedNotificationCenter.default()
        for name in [kTISNotifySelectedKeyboardInputSourceChanged, kTISNotifyEnabledKeyboardInputSourcesChanged].compactMap({ $0 }) {
            observers.append(dnc.addObserver(forName: Notification.Name(name as String), object: nil, queue: .main) { [weak self] _ in
                self?.push(force: false)
            })
        }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updatePolling()
        })
        observers.append(nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updatePolling()
        })
        updatePolling()
        // @Published emits before the property changes.
        subscription = settings.$followMacKeyboard.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] on in
            self?.updatePolling()
            if on {
                self?.push(force: true)
            } else {
                self?.last = nil
                _ = self?.send("keyboard-layout 0 us")
            }
        }
        if !settings.followMacKeyboard { _ = send("keyboard-layout 0 us") }
    }

    /// The guest agent opened its port (after a boot or restart): send the layout even if it
    /// matches the last one cached by this launcher process.
    func guestReady() {
        guestConnected = true
        updatePolling()
        if settings.followMacKeyboard { push(force: true) } else { _ = send("keyboard-layout 0 us") }
    }

    /// The focused app changed inside the guest (Steam / a game): reassert the layout in case
    /// the Xwayland keymap was reset or the previous request arrived before Xwayland was up.
    func focused(_ focus: GuestFocus) {
        if !guestConnected {
            guestConnected = true
            updatePolling()
        }
        push(force: true)
    }

    private func updatePolling() {
        let on = guestConnected && settings.followMacKeyboard && NSApp.isActive
        guard on != (poll != nil) else { return }
        poll?.invalidate()
        poll = nil
        guard on else { return }
        currentID = KeyboardLayoutSync.currentID()
        let t = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            guard let self else { return }
            let id = KeyboardLayoutSync.currentID()
            if id != self.currentID {
                self.currentID = id
                self.push(force: false)
            }
        }
        t.tolerance = 0.01
        RunLoop.main.add(t, forMode: .common)
        poll = t
    }

    private static func currentID() -> String {
        guard let s = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else { return "" }
        return property(s, kTISPropertyInputSourceID) as? String ?? ""
    }

    private func push(force: Bool) {
        guard settings.followMacKeyboard, let line = KeyboardLayoutSync.request() else { return }
        guard force || line != last else { return }
        if send(line) {
            if line != last { log("keyboard: \(line)") }
            last = line
        }
    }

    /// The active layout as a single XKB spec (e.g. `jp`, `us(dvorak)`), nil when unknown.
    static func activeSpec() -> String? {
        guard let current = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else { return nil }
        return xkb(for: current)
    }

    /// `keyboard-layout …` for the Mac's layouts now, nil without any.
    static func request() -> String? {
        guard let current = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let active = xkb(for: current) else { return nil }
        return request(specs: enabledLayouts().compactMap { xkb(for: $0) }, active: active)
    }

    /// XKB supports four groups; keep input-menu order, replacing the last if active is later.
    static func request(specs: [String], active: String) -> String {
        var selected: [String] = []
        for spec in specs where !selected.contains(spec) {
            if selected.count < 4 { selected.append(spec) }
        }
        if !selected.contains(active) {
            if selected.count == 4 { selected.removeLast() }
            selected.append(active)
        }
        let index = selected.firstIndex(of: active)!
        return "keyboard-layout \(index) " + selected.joined(separator: " ")
    }

    /// The enabled keyboard layouts (not input methods: their layout is the current one when
    /// they are selected), in the order of the Input menu.
    private static func enabledLayouts() -> [TISInputSource] {
        let filter = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource,
                      kTISPropertyInputSourceType: kTISTypeKeyboardLayout] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else { return [] }
        return list
    }

    private static func property(_ s: TISInputSource, _ key: CFString) -> AnyObject? {
        guard let p = TISGetInputSourceProperty(s, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
    }

    static func xkb(for s: TISInputSource) -> String? {
        let id = property(s, kTISPropertyInputSourceID) as? String ?? ""
        let languages = property(s, kTISPropertyInputSourceLanguages) as? [String] ?? []
        return xkb(id: id, languages: languages, jis: isJIS)
    }

    /// Only explicit names and unambiguous first languages; never guess an XKB country code.
    /// On JIS hardware the US-like layouts and Japanese input methods use the JIS positions
    /// (Mac's ABC on a JIS keyboard types `@` at the `[` key and `¥` at the yen key).
    static func xkb(id: String, languages: [String], jis: Bool = false) -> String? {
        let name = id.hasPrefix("com.apple.keylayout.") ? String(id.dropFirst("com.apple.keylayout.".count)) : ""
        if jis {
            if name == "KANA" { return "jp(kana)" }
            if name == "Japanese" || name.hasPrefix("Japanese-") { return "jp(OADG109A)" }
            if let spec = byName[name], spec == "us" || spec == "us(intl)" || spec.hasPrefix("us(") {
                return "jp(OADG109A)"
            }
            if name.isEmpty, let language = languages.first, language == "ja" || language == "en" {
                return "jp(OADG109A)"
            }
        }
        if let spec = byName[name] { return spec }
        guard let language = languages.first else { return nil }
        if language == "ja" { return "us" }   // Japanese input method on a non-JIS keyboard
        return byLanguage[language]
    }

    private static let byName: [String: String] = [
        "US": "us", "ABC": "us", "USExtended": "us", "Australian": "us", "Canadian": "us",
        "USInternational-PC": "us(intl)", "Dvorak": "us(dvorak)", "Colemak": "us(colemak)",
        "DVORAK-QWERTYCMD": "us(dvorak)", "Dvorak-Left": "us(dvorak-l)", "Dvorak-Right": "us(dvorak-r)",
        "Hawaiian": "us",
        "Japanese": "jp(OADG109A)", "Japanese-Kana": "jp(OADG109A)", "Japanese-Romaji": "jp(OADG109A)", "KANA": "jp(kana)",
        "British": "gb(mac)", "British-PC": "gb", "Irish": "ie",
        "Russian": "ru(mac)", "RussianWin": "ru(winkeys)", "Russian-Phonetic": "ru(phonetic_mac)",
        "Ukrainian": "ua(macOS)", "Ukrainian-PC": "ua(winkeys)", "Byelorussian": "by",
        "Ukrainian-QWERTY": "ua(phonetic)",
        "German": "de(mac)", "Austrian": "at(mac)", "SwissGerman": "ch(de_mac)", "SwissFrench": "ch(fr_mac)",
        "French": "fr(mac)", "French-PC": "fr", "Belgian": "be", "Spanish": "es", "Spanish-ISO": "es",
        "Italian": "it(mac)", "Italian-Pro": "it", "Portuguese": "pt(mac)", "Brazilian": "br",
        "Brazilian-ABNT2": "br", "Brazilian-Pro": "br",
        "Canadian-CSA": "ca(multix)", "CanadianFrench-PC": "ca(fr-legacy)",
        "Swedish": "se(mac)", "Swedish-Pro": "se", "Norwegian": "no(mac)", "Danish": "dk(mac)", "Finnish": "fi(mac)",
        "Dutch": "nl(mac)", "Polish": "pl", "PolishPro": "pl", "Czech": "cz", "Czech-QWERTY": "cz(qwerty)",
        "Slovak": "sk", "Slovak-QWERTY": "sk(qwerty)", "Hungarian": "hu", "Hungarian-QWERTY": "hu(qwerty)",
        "Turkish": "tr(f)", "Turkish-Standard": "tr(f)", "Turkish-QWERTY": "tr", "Turkish-QWERTY-PC": "tr", "Greek": "gr",
        "Hebrew": "il", "Hebrew-QWERTY": "il(phonetic)", "Bulgarian-Phonetic": "bg(phonetic)",
        "Arabic-AZERTY": "ara(azerty)", "Serbian-Latin": "rs(latin)", "Sinhala": "lk(sin_phonetic)",
        "Sinhala-QWERTY": "lk(sin_phonetic)", "NorthernSami": "no(smi)",
        "Kazakh": "kz", "Georgian-QWERTY": "ge", "Armenian-HMQWERTY": "am",
    ]

    /// Closed language allowlist, not a general ISO language → XKB country conversion.
    private static let byLanguage: [String: String] = [
        "en": "us", "ru": "ru", "uk": "ua", "be": "by", "kk": "kz", "he": "il", "el": "gr", "cs": "cz", "da": "dk",
        "sv": "se", "ko": "kr", "ka": "ge", "hy": "am", "et": "ee", "sl": "si",
        "fa": "ir", "ar": "ara", "vi": "vn", "nb": "no", "nn": "no",
        "de": "de", "fr": "fr", "es": "es", "it": "it", "pl": "pl", "lt": "lt", "lv": "lv",
        "fi": "fi", "is": "is", "hu": "hu", "sk": "sk", "bg": "bg", "ro": "ro", "th": "th",
    ]

    /// SettingsSelfTest: the mapping of a few layouts.
    static func selfCheck() -> [String] {
        var problems: [String] = []
        for (id, languages, want) in [("com.apple.keylayout.ABC", ["en"], "us"),
                                      ("com.apple.keylayout.Japanese", ["ja"], "jp(OADG109A)"),
                                      ("com.apple.keylayout.Japanese-Kana", ["ja"], "jp(OADG109A)"),
                                      ("com.apple.keylayout.KANA", ["ja"], "jp(kana)"),
                                      ("com.apple.keylayout.Russian", ["ru"], "ru(mac)"),
                                      ("com.apple.keylayout.RussianWin", ["ru"], "ru(winkeys)"),
                                      ("com.apple.keylayout.Hawaiian", ["haw", "en"], "us"),
                                      ("com.apple.keylayout.Lithuanian", ["lt"], "lt"),
                                      ("com.apple.keylayout.Ukrainian-QWERTY", ["uk"], "ua(phonetic)"),
                                      ("com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese", ["ja"], "us")] {
            let got = xkb(id: id, languages: languages)
            if got != want { problems.append("keyboard layout \(id): \(got ?? "nil"), expected \(want)") }
        }
        for (name, want) in [
            ("Spanish", "es"), ("Brazilian-ABNT2", "br"), ("Brazilian-Pro", "br"),
            ("Canadian-CSA", "ca(multix)"), ("CanadianFrench-PC", "ca(fr-legacy)"),
            ("Turkish", "tr(f)"), ("Turkish-Standard", "tr(f)"),
            ("DVORAK-QWERTYCMD", "us(dvorak)"), ("Dvorak-Left", "us(dvorak-l)"), ("Dvorak-Right", "us(dvorak-r)"),
            ("Serbian-Latin", "rs(latin)"), ("Sinhala", "lk(sin_phonetic)"), ("NorthernSami", "no(smi)"),
            ("Hungarian-QWERTY", "hu(qwerty)"), ("Slovak-QWERTY", "sk(qwerty)"),
            ("Bulgarian-Phonetic", "bg(phonetic)"), ("Hebrew-QWERTY", "il(phonetic)"), ("Arabic-AZERTY", "ara(azerty)")
        ] {
            if xkb(id: "com.apple.keylayout." + name, languages: []) != want {
                problems.append("keyboard layout \(name): expected \(want)")
            }
        }
        for language in ["bn", "ur", "sq", "cy", "ga", "mi", "ta", "te", "gu", "km", "lo", "ne", "tk", "ky", "sr-Latn"] {
            if xkb(id: "unknown", languages: [language]) != nil {
                problems.append("keyboard layout: guessed \(language)")
            }
        }
        for (id, languages, want) in [("com.apple.keylayout.ABC", ["en"], "jp(OADG109A)"),
                                      ("com.apple.keylayout.US", ["en"], "jp(OADG109A)"),
                                      ("com.apple.keylayout.KANA", ["ja"], "jp(kana)"),
                                      ("com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese", ["ja"], "jp(OADG109A)"),
                                      ("com.apple.keylayout.Russian", ["ru"], "ru(mac)")] {
            let got = xkb(id: id, languages: languages, jis: true)
            if got != want { problems.append("JIS keyboard layout \(id): \(got ?? "nil"), expected \(want)") }
        }
        if request(specs: ["us", "ru", "de", "fr", "es"], active: "es") != "keyboard-layout 3 us ru de es" {
            problems.append("keyboard layout: active fifth layout lost")
        }
        log("selftest-settings: keyboard layout (JIS: \(isJIS)): \(problems.isEmpty ? "ok" : "FAIL: \(problems.joined(separator: "; "))")")
        return problems
    }
}
