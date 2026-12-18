import AppKit
import GameController
import os

/// RetroPad button ids from libretro.h.
enum RetroButton: Int, CaseIterable, Codable, Sendable {
    case b = 0, y, select, start, up, down, left, right, a, x, l, r, l2, r2, l3, r3

    var label: String {
        switch self {
        case .b: "B"; case .y: "Y"; case .a: "A"; case .x: "X"
        case .select: "Select"; case .start: "Start"
        case .up: "Up"; case .down: "Down"; case .left: "Left"; case .right: "Right"
        case .l: "L"; case .r: "R"; case .l2: "L2"; case .r2: "R2"; case .l3: "L3"; case .r3: "R3"
        }
    }
}

enum Hotkey: Sendable { case menu, saveState, loadState, fastForward(Bool), screenshot }

/// The keyboard or one connected controller, and the player it drives.
struct InputDevice: Identifiable, Equatable, Sendable {
    static let keyboardID = "keyboard"
    let id: String
    let name: String
    /// 0-3 for players 1-4, nil when switched off.
    var port: Int?
    var isKeyboard: Bool { id == Self.keyboardID }
}

extension Notification.Name {
    /// Posted on the main thread with the new `[InputDevice]` as `object`.
    static let inputDevicesChanged = Notification.Name("ArcadeGlowInputDevicesChanged")
    /// Posted on the main thread with the device id as `object` when a controller button goes down.
    static let inputDeviceActivity = Notification.Name("ArcadeGlowInputDeviceActivity")
}

/// Collects keyboard and game controller state into libretro-shaped data.
/// Writers: main thread (keyboard) and the controller queue. Reader: emulation thread.
final class InputHub: @unchecked Sendable {
    static let shared = InputHub()

    struct Snapshot {
        var buttons = [UInt16](repeating: 0, count: 4)
        var analog = [[Int16]](repeating: [0, 0, 0, 0], count: 4) // lx, ly, rx, ry
    }

    private var lock = os_unfair_lock()
    private var keyboardMask: UInt16 = 0
    /// I J K L act as the right stick (N64 C-buttons, PSP camera).
    private var keyboardRightStick: UInt8 = 0
    /// Per connected controller ("slot"), routed to a player port by `slotPort`.
    private static let maxPads = 8
    private var padMask = [UInt16](repeating: 0, count: maxPads)
    private var padAnalog = [[Int16]](repeating: [0, 0, 0, 0], count: maxPads)
    private var slotPort = [Int?](repeating: nil, count: maxPads)
    private var slotID = [String](repeating: "", count: maxPads)
    private var keyboardPort: Int? = 0
    private(set) var devices: [InputDevice] = []
    private static let assignmentKey = "playerAssignment"
    private let queue = DispatchQueue(label: "arcadeglow.controllers", qos: .userInteractive)

    /// Fired on the main thread.
    var onHotkey: ((Hotkey) -> Void)?
    var onControllersChanged: (([String]) -> Void)?

    /// macOS virtual key code -> action, built from the user's bindings.
    private var codeMap: [UInt16: InputAction] = [:]
    /// Gamepad face buttons follow their printed labels (Xbox A = RetroPad A) instead of positions.
    var swapFaceButtons: Bool {
        get { os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }; return swapFace }
        set { os_unfair_lock_lock(&lock); swapFace = newValue; os_unfair_lock_unlock(&lock) }
    }
    private var swapFace = false
    /// Set while Settings is recording a key, so a running game doesn't also see it.
    var captureSuspended = false

    func action(for code: UInt16) -> InputAction? { codeMap[code] }

    func apply(_ bindings: KeyBindingMap) {
        var map: [UInt16: InputAction] = [:]
        for action in InputAction.allCases { for code in bindings[action] ?? [] { map[code] = action } }
        codeMap = map
        releaseAll()
    }

    /// Java phone games: number keys act as the keypad and arrows stay a plain
    /// d-pad (FreeJ2ME reads the left stick as 2/4/6/8, which would double every press).
    var phoneMode = false {
        didSet { if phoneMode != oldValue { releaseAll() } }
    }

    /// Keyboard layout for phone games. FreeJ2ME's pad mapping: Y = fire, Select/Start =
    /// left/right soft key, A/B = 9/7, L/R = 1/3, X = 0, L2/R2 = * and #, L3 = 5.
    static let phoneKeymap: [UInt16: RetroButton] = [
        126: .up, 125: .down, 123: .left, 124: .right,
        6: .y, 36: .y, 76: .y, 49: .y,   // Z, Return, Enter, Space: fire / OK
        12: .select, 13: .start,          // Q, W: left and right soft keys
        51: .start,                       // Delete: back (right soft key)
        18: .l, 19: .up, 20: .r, 21: .left, 23: .l3, 22: .right, 26: .b, 28: .down, 25: .a, 29: .x, // 1-9, 0
        83: .l, 84: .down, 85: .r, 86: .left, 87: .l3, 88: .right, 89: .b, 91: .up, 92: .a, 82: .x, // numpad
        67: .l2, 75: .l2, 0: .l2, 1: .r2, // numpad * and /, A = *, S = #
    ]

    private init() {
        apply(KeyBindingStore.load())
        swapFace = UserDefaults.standard.bool(forKey: KeyBindingStore.swapKey)
        GCController.shouldMonitorBackgroundEvents = true
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in self?.rebindControllers() }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in self?.rebindControllers() }
        GCController.startWirelessControllerDiscovery {}
        rebindControllers()
    }

    func snapshot() -> Snapshot {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        var s = Snapshot()
        for slot in 0..<Self.maxPads {
            guard let p = slotPort[slot] else { continue }
            s.buttons[p] |= padMask[slot]
            if s.analog[p] == [0, 0, 0, 0] { s.analog[p] = padAnalog[slot] }
        }
        guard let k = keyboardPort else { return s }
        s.buttons[k] |= keyboardMask
        // Keyboard players get analog sticks too: arrows drive the left stick
        // (N64 and PSP games mostly ignore the d-pad), IJKL the right one.
        func axis(_ neg: Bool, _ pos: Bool) -> Int16 { neg == pos ? 0 : (neg ? -32767 : 32767) }
        func bit(_ b: RetroButton) -> Bool { keyboardMask & (1 << b.rawValue) != 0 }
        if !phoneMode && s.analog[k][0] == 0 && s.analog[k][1] == 0 {
            s.analog[k][0] = axis(bit(.left), bit(.right))
            s.analog[k][1] = axis(bit(.up), bit(.down))
        }
        if s.analog[k][2] == 0 && s.analog[k][3] == 0 {
            let r = keyboardRightStick
            s.analog[k][2] = axis(r & 4 != 0, r & 8 != 0)
            s.analog[k][3] = axis(r & 1 != 0, r & 2 != 0)
        }
        return s
    }

    func releaseAll() {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        keyboardMask = 0
        keyboardRightStick = 0
    }

    // MARK: Keyboard

    /// Returns true when the event was consumed.
    func handleKey(code: UInt16, down: Bool, isRepeat: Bool) -> Bool {
        let action = codeMap[code]
        switch action {
        case .menu: if down && !isRepeat { onHotkey?(.menu) }; return true
        case .saveState: if down && !isRepeat { onHotkey?(.saveState) }; return true
        case .loadState: if down && !isRepeat { onHotkey?(.loadState) }; return true
        case .fastForward: if !isRepeat { onHotkey?(.fastForward(down)) }; return true
        default: break
        }
        let button: RetroButton
        if phoneMode {
            guard let b = Self.phoneKeymap[code] else { return false }
            button = b
        } else if let bit = action?.stickBit {
            os_unfair_lock_lock(&lock)
            if down { keyboardRightStick |= bit } else { keyboardRightStick &= ~bit }
            os_unfair_lock_unlock(&lock)
            return true
        } else if let b = action?.button {
            button = b
        } else {
            return false
        }
        os_unfair_lock_lock(&lock)
        if down { keyboardMask |= 1 << button.rawValue } else { keyboardMask &= ~(1 << button.rawValue) }
        os_unfair_lock_unlock(&lock)
        return true
    }

    /// Modifier keys arrive as flagsChanged; work out press vs release from the flags.
    func handleFlags(code: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        let down: Bool
        switch code {
        case 56, 60: down = flags.contains(.shift)
        case 59, 62: down = flags.contains(.control)
        case 58, 61: down = flags.contains(.option)
        default: return false
        }
        return handleKey(code: code, down: down, isRepeat: false)
    }

    // MARK: Controllers

    private func rebindControllers() {
        let pads = Array(GCController.controllers().filter { $0.extendedGamepad != nil || $0.microGamepad != nil }.prefix(Self.maxPads))
        // Identical pads share a vendor name, so number repeats ("Xbox Wireless Controller #2").
        var seen: [String: Int] = [:]
        let ids: [String] = pads.map { pad in
            let name = pad.vendorName ?? "Controller"
            seen[name, default: 0] += 1
            return seen[name]! == 1 ? name : "\(name) #\(seen[name]!)"
        }
        let saved = Self.savedAssignment()
        os_unfair_lock_lock(&lock)
        padMask = [UInt16](repeating: 0, count: Self.maxPads)
        padAnalog = [[Int16]](repeating: [0, 0, 0, 0], count: Self.maxPads)
        menuLatch = [Bool](repeating: false, count: Self.maxPads)
        slotPort = [Int?](repeating: nil, count: Self.maxPads)
        slotID = [String](repeating: "", count: Self.maxPads)
        keyboardPort = Self.port(from: saved[InputDevice.keyboardID], fallback: 0)
        for (slot, id) in ids.enumerated() {
            // New pads take players in connect order, the way they always have.
            slotPort[slot] = Self.port(from: saved[id], fallback: min(slot, 3))
            slotID[slot] = id
        }
        var list = [InputDevice(id: InputDevice.keyboardID, name: "Keyboard", port: keyboardPort)]
        for (slot, id) in ids.enumerated() { list.append(InputDevice(id: id, name: id, port: slotPort[slot])) }
        devices = list
        os_unfair_lock_unlock(&lock)

        for (slot, pad) in pads.enumerated() {
            pad.handlerQueue = queue
            pad.playerIndex = slotPort[slot].flatMap { GCControllerPlayerIndex(rawValue: $0) } ?? .indexUnset
            if let ext = pad.extendedGamepad {
                ext.valueChangedHandler = { [weak self] gp, _ in self?.read(extended: gp, slot: slot) }
            } else if let micro = pad.microGamepad {
                micro.valueChangedHandler = { [weak self] gp, _ in self?.read(micro: gp, slot: slot) }
            }
        }
        onControllersChanged?(ids)
        NotificationCenter.default.post(name: .inputDevicesChanged, object: list)
    }

    /// Stored value: a port 0-3, or -1 for off. Missing means automatic.
    private static func port(from stored: Int?, fallback: Int) -> Int? {
        guard let stored else { return fallback }
        return (0...3).contains(stored) ? stored : nil
    }

    private static func savedAssignment() -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: assignmentKey) as? [String: Int] ?? [:]
    }

    /// Point a device at a player (0-3), or nil to switch it off. Remembered by device name.
    func assign(_ deviceID: String, to port: Int?) {
        var saved = Self.savedAssignment()
        saved[deviceID] = port ?? -1
        UserDefaults.standard.set(saved, forKey: Self.assignmentKey)
        releaseAll()
        rebindControllers()
    }

    /// Back to keyboard and first pad on player 1, other pads in connect order.
    func resetAssignments() {
        UserDefaults.standard.removeObject(forKey: Self.assignmentKey)
        releaseAll()
        rebindControllers()
    }

    var hasCustomAssignments: Bool { !Self.savedAssignment().isEmpty }

    private static func axis(_ v: Float) -> Int16 { Int16(max(-32767, min(32767, v * 32767))) }

    private func read(extended gp: GCExtendedGamepad, slot: Int) {
        var m: UInt16 = 0
        func set(_ b: RetroButton, _ on: Bool) { if on { m |= 1 << b.rawValue } }
        let stick = gp.leftThumbstick
        // Nintendo-style RetroPad: B is the bottom face button.
        if swapFaceButtons {
            set(.a, gp.buttonA.isPressed); set(.b, gp.buttonB.isPressed)
            set(.x, gp.buttonX.isPressed); set(.y, gp.buttonY.isPressed)
        } else {
            set(.b, gp.buttonA.isPressed); set(.a, gp.buttonB.isPressed)
            set(.y, gp.buttonX.isPressed); set(.x, gp.buttonY.isPressed)
        }
        set(.l, gp.leftShoulder.isPressed); set(.r, gp.rightShoulder.isPressed)
        set(.l2, gp.leftTrigger.isPressed); set(.r2, gp.rightTrigger.isPressed)
        set(.l3, gp.leftThumbstickButton?.isPressed ?? false); set(.r3, gp.rightThumbstickButton?.isPressed ?? false)
        set(.start, gp.buttonMenu.isPressed); set(.select, gp.buttonOptions?.isPressed ?? false)
        set(.up, gp.dpad.up.isPressed || stick.yAxis.value > 0.5)
        set(.down, gp.dpad.down.isPressed || stick.yAxis.value < -0.5)
        set(.left, gp.dpad.left.isPressed || stick.xAxis.value < -0.5)
        set(.right, gp.dpad.right.isPressed || stick.xAxis.value > 0.5)
        let analog: [Int16] = [Self.axis(stick.xAxis.value), Self.axis(-stick.yAxis.value),
                               Self.axis(gp.rightThumbstick.xAxis.value), Self.axis(-gp.rightThumbstick.yAxis.value)]
        let home = gp.buttonHome?.isPressed ?? false
        let combo = (m & (1 << RetroButton.select.rawValue)) != 0 && (m & (1 << RetroButton.start.rawValue)) != 0

        os_unfair_lock_lock(&lock)
        let wasMenu = menuLatch[slot]
        menuLatch[slot] = home || combo
        let wasIdle = padMask[slot] == 0
        padMask[slot] = m; padAnalog[slot] = analog
        let id = slotID[slot]
        os_unfair_lock_unlock(&lock)
        if wasIdle && m != 0 { announce(id) }
        // Home, or Select+Start, opens the pause menu.
        if (home || combo) && !wasMenu { DispatchQueue.main.async { self.onHotkey?(.menu) } }
    }

    private var menuLatch = [Bool](repeating: false, count: maxPads)

    private func announce(_ id: String) {
        DispatchQueue.main.async { NotificationCenter.default.post(name: .inputDeviceActivity, object: id) }
    }

    private func read(micro gp: GCMicroGamepad, slot: Int) {
        var m: UInt16 = 0
        func set(_ b: RetroButton, _ on: Bool) { if on { m |= 1 << b.rawValue } }
        set(.b, gp.buttonA.isPressed); set(.a, gp.buttonX.isPressed)
        set(.start, gp.buttonMenu.isPressed)
        set(.up, gp.dpad.up.isPressed); set(.down, gp.dpad.down.isPressed)
        set(.left, gp.dpad.left.isPressed); set(.right, gp.dpad.right.isPressed)
        os_unfair_lock_lock(&lock)
        let wasIdle = padMask[slot] == 0
        padMask[slot] = m
        let id = slotID[slot]
        os_unfair_lock_unlock(&lock)
        if wasIdle && m != 0 { announce(id) }
    }
}
