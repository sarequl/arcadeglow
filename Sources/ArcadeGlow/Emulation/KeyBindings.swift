import AppKit
import Carbon.HIToolbox

/// Everything a keyboard key can be bound to.
enum InputAction: String, CaseIterable, Codable, Sendable {
    case up, down, left, right
    case b, a, y, x, l, r, l2, r2, l3, r3, start, select
    case stickUp, stickDown, stickLeft, stickRight
    case menu, saveState, loadState, fastForward

    enum Group: String, CaseIterable { case movement = "D-Pad", buttons = "Buttons", stick = "Right Stick", shortcuts = "Shortcuts" }

    var group: Group {
        switch self {
        case .up, .down, .left, .right: .movement
        case .stickUp, .stickDown, .stickLeft, .stickRight: .stick
        case .menu, .saveState, .loadState, .fastForward: .shortcuts
        default: .buttons
        }
    }

    var label: String {
        switch self {
        case .stickUp: "Up"; case .stickDown: "Down"; case .stickLeft: "Left"; case .stickRight: "Right"
        case .menu: "Pause menu"; case .saveState: "Save state"; case .loadState: "Load state"
        case .fastForward: "Fast-forward (hold)"
        default: button?.label ?? rawValue
        }
    }

    /// Label with enough context to stand alone ("D-Pad Up", "B").
    var fullLabel: String {
        switch group {
        case .movement, .stick: "\(group.rawValue) \(label)"
        default: label
        }
    }

    var button: RetroButton? {
        switch self {
        case .up: .up; case .down: .down; case .left: .left; case .right: .right
        case .b: .b; case .a: .a; case .y: .y; case .x: .x
        case .l: .l; case .r: .r; case .l2: .l2; case .r2: .r2; case .l3: .l3; case .r3: .r3
        case .start: .start; case .select: .select
        default: nil
        }
    }

    /// Bit in InputHub's keyboard right-stick mask.
    var stickBit: UInt8? {
        switch self { case .stickUp: 1; case .stickDown: 2; case .stickLeft: 4; case .stickRight: 8; default: nil }
    }
}

typealias KeyBindingMap = [InputAction: [UInt16]]

/// Reads and writes bindings in UserDefaults. Safe from any thread.
enum KeyBindingStore {
    static let defaultsKey = "keyBindings"
    static let swapKey = "swapFaceButtons"

    /// RetroArch-style defaults.
    static let defaults: KeyBindingMap = [
        .up: [126], .down: [125], .left: [123], .right: [124],
        .b: [6], .a: [7], .y: [0], .x: [1],          // Z X A S
        .l: [12], .r: [13], .l2: [14], .r2: [15],    // Q W E R
        .l3: [], .r3: [],
        .start: [36, 76], .select: [56, 60, 51],     // Return, Enter / Shift, Delete
        .stickUp: [34], .stickDown: [40], .stickLeft: [38], .stickRight: [37], // I K J L
        .menu: [53], .saveState: [120], .loadState: [118], .fastForward: [48],  // Esc F2 F4 Tab
    ]

    static func load() -> KeyBindingMap {
        var map = defaults
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode([String: [UInt16]].self, from: data) {
            for (key, codes) in saved { if let action = InputAction(rawValue: key) { map[action] = codes } }
        }
        return map
    }

    static func save(_ map: KeyBindingMap) {
        let plain = Dictionary(uniqueKeysWithValues: map.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(plain) { UserDefaults.standard.set(data, forKey: defaultsKey) }
    }

    static func reset() { UserDefaults.standard.removeObject(forKey: defaultsKey) }
}

/// Settings-side model: edits bindings and pushes them into InputHub.
@MainActor @Observable
final class KeyBindings {
    static let shared = KeyBindings()

    private(set) var map: KeyBindingMap = KeyBindingStore.load()
    private(set) var recording: InputAction?
    /// Shown under the list after a key moved from one action to another.
    private(set) var note: String?
    var swapFaceButtons = UserDefaults.standard.bool(forKey: KeyBindingStore.swapKey) {
        didSet {
            UserDefaults.standard.set(swapFaceButtons, forKey: KeyBindingStore.swapKey)
            InputHub.shared.swapFaceButtons = swapFaceButtons
        }
    }

    @ObservationIgnored private var monitor: Any?

    var isDefault: Bool { map == KeyBindingStore.defaults }

    func keys(for action: InputAction) -> [UInt16] { map[action] ?? [] }

    func startRecording(_ action: InputAction) {
        stopRecording()
        recording = action
        note = nil
        InputHub.shared.captureSuspended = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return self.capture(event) ? nil : event
        }
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        InputHub.shared.captureSuspended = false
    }

    func clear(_ action: InputAction) {
        map[action] = []
        commit()
        stopRecording()
    }

    func restoreDefaults() {
        stopRecording()
        map = KeyBindingStore.defaults
        note = nil
        KeyBindingStore.reset()
        InputHub.shared.apply(map)
    }

    private func capture(_ event: NSEvent) -> Bool {
        guard let action = recording else { return false }
        let code = event.keyCode
        if event.type == .flagsChanged {
            // Bind a modifier on press; ignore Command, which drives menu shortcuts.
            guard KeyNames.modifierCodes.contains(code), !KeyNames.commandCodes.contains(code),
                  !event.modifierFlags.intersection([.shift, .control, .option]).isEmpty else { return true }
        } else {
            if event.modifierFlags.contains(.command) { return false }
            // Esc cancels, except when binding the pause menu, where Esc is the natural pick.
            if code == 53 && action != .menu { stopRecording(); return true }
        }
        bind(code, to: action)
        return true
    }

    private func bind(_ code: UInt16, to action: InputAction) {
        var moved: [InputAction] = []
        for (other, codes) in map where other != action && codes.contains(code) {
            map[other] = codes.filter { $0 != code }
            moved.append(other)
        }
        map[action] = [code]
        if let from = moved.first {
            let orphaned = (map[from] ?? []).isEmpty ? " \(from.fullLabel) has no key now." : ""
            note = "\(KeyNames.name(code)) moved from \(from.fullLabel) to \(action.fullLabel).\(orphaned)"
        }
        commit()
        stopRecording()
    }

    private func commit() {
        KeyBindingStore.save(map)
        InputHub.shared.apply(map)
    }
}

/// Human names for macOS virtual key codes, following the active keyboard layout.
enum KeyNames {
    static let modifierCodes: Set<UInt16> = [56, 60, 59, 62, 58, 61, 55, 54]
    static let commandCodes: Set<UInt16> = [55, 54]

    private static let special: [UInt16: String] = [
        126: "↑", 125: "↓", 123: "←", 124: "→",
        36: "Return", 76: "Enter", 51: "Delete", 117: "Fwd Delete", 53: "Esc", 48: "Tab", 49: "Space",
        56: "Shift", 60: "Right Shift", 59: "Control", 62: "Right Control", 58: "Option", 61: "Right Option",
        57: "Caps Lock", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
        82: "Num 0", 83: "Num 1", 84: "Num 2", 85: "Num 3", 86: "Num 4", 87: "Num 5", 88: "Num 6",
        89: "Num 7", 91: "Num 8", 92: "Num 9", 65: "Num .", 67: "Num *", 69: "Num +", 75: "Num /",
        78: "Num −", 81: "Num =", 71: "Clear",
    ]

    static func name(_ code: UInt16) -> String {
        special[code] ?? layoutName(code) ?? "Key \(code)"
    }

    private static func layoutName(_ code: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var dead: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text.uppercased()
    }
}
