import Foundation
import CLibretro
import Darwin

enum CoreError: LocalizedError {
    case open(String), symbol(String), api(UInt32), loadFailed, unsupportedHardwareRender, noRom(String)
    var errorDescription: String? {
        switch self {
        case .open(let m): "Couldn't open the core: \(m)"
        case .symbol(let s): "The core is missing \(s)."
        case .api(let v): "Unsupported libretro API version \(v)."
        case .loadFailed: "The core refused to load this game. It may be a bad dump, or need a BIOS file in the System folder."
        case .unsupportedHardwareRender: "Couldn't create the OpenGL context this core needs."
        case .noRom(let m): m
        }
    }
}

// The C callbacks can't capture context, so they route through the single live core.
// Weak: the emulation thread owns the core, and quitting must actually free it
// (unload, GL teardown) instead of waiting for the next game to replace it.
nonisolated(unsafe) private weak var activeCore: LibretroCore?

private let cbEnvironment: @convention(c) (UInt32, UnsafeMutableRawPointer?) -> Bool = { cmd, data in
    activeCore?.environment(cmd, data) ?? false
}
private let cbVideo: @convention(c) (UnsafeRawPointer?, UInt32, UInt32, Int) -> Void = { data, w, h, pitch in
    guard let data, let core = activeCore else { return } // nil = duplicate frame
    if Int(bitPattern: data) == -1 { core.readHardwareFrame(width: Int(w), height: Int(h)); return }
    core.frameBuffer.write(data, width: Int(w), height: Int(h), pitch: pitch)
}
private let cbAudioSample: @convention(c) (Int16, Int16) -> Void = { l, r in
    var pair: (Int16, Int16) = (l, r)
    withUnsafePointer(to: &pair) { p in
        p.withMemoryRebound(to: Int16.self, capacity: 2) { activeCore?.pushAudio($0, frames: 1) }
    }
}
private let cbAudioBatch: @convention(c) (UnsafePointer<Int16>?, Int) -> Int = { data, frames in
    if let data { activeCore?.pushAudio(data, frames: frames) }
    return frames
}
private let cbInputPoll: @convention(c) () -> Void = {
    activeCore?.input = InputHub.shared.snapshot()
}
/// retro_rumble_interface.set_rumble_state(port, effect, strength).
private let cbSetRumble: @convention(c) (UInt32, UInt32, UInt16) -> Bool = { _, _, _ in true }

private let cbInputState: @convention(c) (UInt32, UInt32, UInt32, UInt32) -> Int16 = { port, device, index, id in
    guard let core = activeCore, port < 4 else { return 0 }
    let p = Int(port)
    switch device & 0xFF {
    case UInt32(RETRO_DEVICE_JOYPAD):
        let mask = core.input.buttons[p]
        if id == UInt32(RETRO_DEVICE_ID_JOYPAD_MASK) { return Int16(bitPattern: mask) }
        return id < 16 && (mask & (1 << id)) != 0 ? 1 : 0
    case UInt32(RETRO_DEVICE_ANALOG):
        guard index < 2, id < 2 else { return 0 }
        return core.input.analog[p][Int(index * 2 + id)]
    default:
        return 0
    }
}

/// A loaded libretro core. Every call into the core happens on the emulation thread.
final class LibretroCore {
    // libretro entry points
    private typealias VoidFn = @convention(c) () -> Void
    private typealias SetEnvFn = @convention(c) (retro_environment_t?) -> Void
    private typealias SetVideoFn = @convention(c) (retro_video_refresh_t?) -> Void
    private typealias SetSampleFn = @convention(c) (retro_audio_sample_t?) -> Void
    private typealias SetBatchFn = @convention(c) (retro_audio_sample_batch_t?) -> Void
    private typealias SetPollFn = @convention(c) (retro_input_poll_t?) -> Void
    private typealias SetStateFn = @convention(c) (retro_input_state_t?) -> Void
    private typealias APIVersionFn = @convention(c) () -> UInt32
    private typealias SysInfoFn = @convention(c) (UnsafeMutablePointer<retro_system_info>?) -> Void
    private typealias AVInfoFn = @convention(c) (UnsafeMutablePointer<retro_system_av_info>?) -> Void
    private typealias LoadGameFn = @convention(c) (UnsafePointer<retro_game_info>?) -> Bool
    private typealias SizeFn = @convention(c) () -> Int
    private typealias SerializeFn = @convention(c) (UnsafeMutableRawPointer?, Int) -> Bool
    private typealias UnserializeFn = @convention(c) (UnsafeRawPointer?, Int) -> Bool
    private typealias MemDataFn = @convention(c) (UInt32) -> UnsafeMutableRawPointer?
    private typealias MemSizeFn = @convention(c) (UInt32) -> Int
    private typealias PortDeviceFn = @convention(c) (UInt32, UInt32) -> Void

    private let handle: UnsafeMutableRawPointer
    private let tempCopy: URL
    let corePath: URL

    private let fnInit: VoidFn, fnDeinit: VoidFn, fnRun: VoidFn, fnReset: VoidFn, fnUnload: VoidFn
    private let fnLoadGame: LoadGameFn, fnAVInfo: AVInfoFn, fnSysInfo: SysInfoFn
    private let fnSerializeSize: SizeFn, fnSerialize: SerializeFn, fnUnserialize: UnserializeFn
    private let fnMemData: MemDataFn, fnMemSize: MemSizeFn, fnPortDevice: PortDeviceFn?

    let frameBuffer: FrameBuffer
    fileprivate var input = InputHub.Snapshot()
    var audioSink: AudioRing?
    var muteAudio = false
    var isFastForwarding = false

    private(set) var avInfo = retro_system_av_info()
    private(set) var libraryName = ""
    private(set) var libraryVersion = ""
    private(set) var needFullPath = false
    private var frameTimeCallback: retro_frame_time_callback?
    /// Set when the core asked for OpenGL (N64, PSP). nil means software rendering.
    private var hwRender: retro_hw_render_callback?
    private var glReady = false
    private var hwPixels: [UInt32] = []
    private var lastFrameTime: UInt64 = 0

    /// Core options (legacy SET_VARIABLES style): key -> chosen value.
    private(set) var options: [CoreOption] = []
    private var optionValues: [String: String] = [:]
    var optionOverrides: [String: String] = LibretroCore.defaultOverrides
    /// Answered by GET_VARIABLE_UPDATE so the core re-reads its options.
    private var optionsChanged = false

    /// Change a core option mid-game. Call on the emulation thread.
    func setOption(_ key: String, _ value: String) {
        optionOverrides[key] = value
        optionsChanged = true
    }

    /// Where a core's own default is a poor fit for ArcadeGlow.
    static let defaultOverrides: [String: String] = [
        // FreeJ2ME tints the whole screen green (Nokia 3410 backlight) whenever a game
        // turns the backlight on, which ruins every colour game.
        "freej2me_backlightcolor": "Disabled",
    ]
    private var cStrings: [UnsafeMutablePointer<CChar>] = []
    private var stringCache: [String: UnsafeMutablePointer<CChar>] = [:]

    let systemDirectory: URL
    let saveDirectory: URL
    private var gameData: Data?
    private var loadedGame = false

    /// Messages the core wants to show (SET_MESSAGE). Called on the emulation thread.
    var onMessage: ((String) -> Void)?
    var onAVInfoChanged: (() -> Void)?

    init(path: URL, systemDirectory: URL, saveDirectory: URL, frameBuffer: FrameBuffer) throws {
        corePath = path
        self.frameBuffer = frameBuffer
        self.systemDirectory = systemDirectory
        self.saveDirectory = saveDirectory

        // Load a private copy so every session gets fresh static state.
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("arcadeglow-cores", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        tempCopy = tmpDir.appendingPathComponent("\(UUID().uuidString)-\(path.lastPathComponent)")
        try FileManager.default.copyItem(at: path, to: tempCopy)

        guard let h = dlopen(tempCopy.path, RTLD_LAZY | RTLD_LOCAL) else {
            let msg = String(cString: dlerror())
            try? FileManager.default.removeItem(at: tempCopy)
            throw CoreError.open(msg)
        }
        handle = h

        func sym<T>(_ name: String, _: T.Type) throws -> T {
            guard let p = dlsym(h, name) else { throw CoreError.symbol(name) }
            return unsafeBitCast(p, to: T.self)
        }
        do {
            let version = try sym("retro_api_version", APIVersionFn.self)()
            guard version == RETRO_API_VERSION else { throw CoreError.api(version) }
            fnInit = try sym("retro_init", VoidFn.self)
            fnDeinit = try sym("retro_deinit", VoidFn.self)
            fnRun = try sym("retro_run", VoidFn.self)
            fnReset = try sym("retro_reset", VoidFn.self)
            fnUnload = try sym("retro_unload_game", VoidFn.self)
            fnLoadGame = try sym("retro_load_game", LoadGameFn.self)
            fnAVInfo = try sym("retro_get_system_av_info", AVInfoFn.self)
            fnSysInfo = try sym("retro_get_system_info", SysInfoFn.self)
            fnSerializeSize = try sym("retro_serialize_size", SizeFn.self)
            fnSerialize = try sym("retro_serialize", SerializeFn.self)
            fnUnserialize = try sym("retro_unserialize", UnserializeFn.self)
            fnMemData = try sym("retro_get_memory_data", MemDataFn.self)
            fnMemSize = try sym("retro_get_memory_size", MemSizeFn.self)
            fnPortDevice = try? sym("retro_set_controller_port_device", PortDeviceFn.self)

            activeCore = self
            try sym("retro_set_environment", SetEnvFn.self)(cbEnvironment)
            try sym("retro_set_video_refresh", SetVideoFn.self)(cbVideo)
            try sym("retro_set_audio_sample", SetSampleFn.self)(cbAudioSample)
            try sym("retro_set_audio_sample_batch", SetBatchFn.self)(cbAudioBatch)
            try sym("retro_set_input_poll", SetPollFn.self)(cbInputPoll)
            try sym("retro_set_input_state", SetStateFn.self)(cbInputState)
        } catch {
            activeCore = nil
            dlclose(h)
            try? FileManager.default.removeItem(at: tempCopy)
            throw error
        }

        var info = retro_system_info()
        fnSysInfo(&info)
        libraryName = info.library_name.map { String(cString: $0) } ?? path.lastPathComponent
        libraryVersion = info.library_version.map { String(cString: $0) } ?? ""
        needFullPath = info.need_fullpath

        fnInit()
    }

    deinit {
        if glReady {
            arcadeglow_gl_make_current()
            hwRender?.context_destroy?()
        }
        if loadedGame { fnUnload() }
        fnDeinit()
        if glReady { arcadeglow_gl_destroy() }
        dlclose(handle)
        try? FileManager.default.removeItem(at: tempCopy)
        cStrings.forEach { free($0) }
    }

    // MARK: Lifecycle

    /// Pass nil for cores that run without content (the built-in demo).
    func loadGame(at url: URL?) throws {
        guard let url else {
            guard fnLoadGame(nil) else { throw CoreError.loadFailed }
            loadedGame = true
            fnAVInfo(&avInfo)
            try startHardwareRendering()
            return
        }
        let pathC = cString(url.path)
        var info = retro_game_info(path: UnsafePointer(pathC), data: nil, size: 0, meta: nil)
        let ok: Bool
        if needFullPath {
            ok = fnLoadGame(&info)
        } else {
            let data = try Data(contentsOf: url)
            gameData = data
            ok = data.withUnsafeBytes { raw -> Bool in
                info.data = raw.baseAddress
                info.size = raw.count
                return fnLoadGame(&info)
            }
        }
        guard ok else { throw CoreError.loadFailed }
        loadedGame = true
        fnAVInfo(&avInfo)
        try startHardwareRendering()
        fnPortDevice?(0, UInt32(RETRO_DEVICE_JOYPAD))
        fnPortDevice?(1, UInt32(RETRO_DEVICE_JOYPAD))
    }

    /// Creates the GL context after the core has loaded content and told us its
    /// maximum resolution, then lets the core build its GL state (context_reset).
    private func startHardwareRendering() throws {
        guard let hw = hwRender else { return }
        let g = avInfo.geometry
        // Generous FBO so internal-resolution changes don't need a realloc.
        let w = max(Int(g.max_width), 1600), h = max(Int(g.max_height), 1200)
        let core = hw.context_type == RETRO_HW_CONTEXT_OPENGL_CORE
        guard arcadeglow_gl_create(core, hw.depth, hw.stencil, UInt32(w), UInt32(h)) else {
            throw CoreError.unsupportedHardwareRender
        }
        glReady = true
        hw.context_reset?()
    }

    fileprivate func readHardwareFrame(width: Int, height: Int) {
        guard glReady, width > 0, height > 0 else { return }
        if hwPixels.count < width * height { hwPixels = [UInt32](repeating: 0, count: width * height) }
        let flip = hwRender?.bottom_left_origin ?? true
        hwPixels.withUnsafeMutableBytes { buf in
            guard arcadeglow_gl_read(buf.baseAddress, UInt32(width), UInt32(height), flip) else { return }
            frameBuffer.write(buf.baseAddress!, width: width, height: height, pitch: width * 4, as: .xrgb8888)
        }
    }

    var usesHardwareRendering: Bool { hwRender != nil }

    func runFrame() {
        if glReady { arcadeglow_gl_make_current() }
        if let cb = frameTimeCallback?.callback {
            let now = DispatchTime.now().uptimeNanoseconds
            let delta = lastFrameTime == 0 ? frameTimeCallback!.reference : Int64((now - lastFrameTime) / 1000)
            lastFrameTime = now
            cb(delta)
        }
        fnRun()
    }

    func reset() { fnReset() }

    var fps: Double { avInfo.timing.fps > 1 ? avInfo.timing.fps : 60 }
    var sampleRate: Double { avInfo.timing.sample_rate > 1 ? avInfo.timing.sample_rate : 44100 }
    var aspectRatio: Double {
        let g = avInfo.geometry
        if g.aspect_ratio > 0 { return Double(g.aspect_ratio) }
        return g.base_height > 0 ? Double(g.base_width) / Double(g.base_height) : 4.0 / 3.0
    }

    fileprivate func pushAudio(_ data: UnsafePointer<Int16>, frames: Int) {
        guard !muteAudio, !isFastForwarding else { return }
        audioSink?.write(data, frames: frames)
    }

    // MARK: Save data

    func serializeState() -> Data? {
        let size = fnSerializeSize()
        guard size > 0 else { return nil }
        var data = Data(count: size)
        let ok = data.withUnsafeMutableBytes { fnSerialize($0.baseAddress, size) }
        return ok ? data : nil
    }

    func unserializeState(_ data: Data) -> Bool {
        data.withUnsafeBytes { fnUnserialize($0.baseAddress, data.count) }
    }

    func readSaveRAM() -> Data? {
        let size = fnMemSize(UInt32(RETRO_MEMORY_SAVE_RAM))
        guard size > 0, let ptr = fnMemData(UInt32(RETRO_MEMORY_SAVE_RAM)) else { return nil }
        return Data(bytes: ptr, count: size)
    }

    func writeSaveRAM(_ data: Data) {
        let size = fnMemSize(UInt32(RETRO_MEMORY_SAVE_RAM))
        guard size > 0, let ptr = fnMemData(UInt32(RETRO_MEMORY_SAVE_RAM)) else { return }
        data.withUnsafeBytes { ptr.copyMemory(from: $0.baseAddress!, byteCount: min(size, data.count)) }
    }

    // MARK: Environment

    private func cString(_ s: String) -> UnsafeMutablePointer<CChar> {
        if let c = stringCache[s] { return c }
        let c = strdup(s)!
        cStrings.append(c)
        stringCache[s] = c
        return c
    }

    fileprivate func environment(_ cmd: UInt32, _ data: UnsafeMutableRawPointer?) -> Bool {
        let exp = UInt32(RETRO_ENVIRONMENT_EXPERIMENTAL)
        switch cmd {
        case 2: // GET_OVERSCAN
            data?.storeBytes(of: false, as: Bool.self); return true
        case 3: // GET_CAN_DUPE
            data?.storeBytes(of: true, as: Bool.self); return true
        case 6: // SET_MESSAGE
            if let msg = data?.assumingMemoryBound(to: retro_message.self).pointee.msg {
                onMessage?(String(cString: msg))
            }
            return true
        case 8: return true // SET_PERFORMANCE_LEVEL
        case 9, 30: // GET_SYSTEM_DIRECTORY, GET_CORE_ASSETS_DIRECTORY
            data?.storeBytes(of: UnsafePointer(cString(systemDirectory.path)), as: UnsafePointer<CChar>?.self); return true
        case 31: // GET_SAVE_DIRECTORY
            data?.storeBytes(of: UnsafePointer(cString(saveDirectory.path)), as: UnsafePointer<CChar>?.self); return true
        case 10: // SET_PIXEL_FORMAT
            guard let raw = data?.load(as: UInt32.self), let f = FrameBuffer.Format(rawValue: raw) else { return false }
            frameBuffer.format = f; return true
        case 11, 35, 36, 44: return true // input descriptors, controller info, memory maps, serialization quirks
        case 14: // SET_HW_RENDER: desktop OpenGL only (macOS tops out at 4.1 core)
            guard let cb = data?.assumingMemoryBound(to: retro_hw_render_callback.self) else { return false }
            let type = cb.pointee.context_type
            let major = cb.pointee.version_major, minor = cb.pointee.version_minor
            switch type {
            case RETRO_HW_CONTEXT_OPENGL_CORE:
                guard major < 4 || (major == 4 && minor <= 1) else { return false }
            case RETRO_HW_CONTEXT_OPENGL:
                break
            default:
                return false // GLES and Vulkan aren't available here
            }
            cb.pointee.get_current_framebuffer = arcadeglow_gl_framebuffer
            cb.pointee.get_proc_address = arcadeglow_gl_proc_address
            hwRender = cb.pointee
            return true
        case 56: // GET_PREFERRED_HW_RENDER
            data?.storeBytes(of: RETRO_HW_CONTEXT_OPENGL_CORE.rawValue, as: UInt32.self); return true
        case 44 | exp: return true // SET_HW_SHARED_CONTEXT
        case 15: // GET_VARIABLE
            guard let v = data?.assumingMemoryBound(to: retro_variable.self), let key = v.pointee.key else { return false }
            let k = String(cString: key)
            guard let value = optionOverrides[k] ?? optionValues[k] else { v.pointee.value = nil; return false }
            v.pointee.value = UnsafePointer(cString(value)); return true
        case 16: // SET_VARIABLES
            guard var p = data?.assumingMemoryBound(to: retro_variable.self) else { return false }
            options = []
            while let key = p.pointee.key {
                let k = String(cString: key)
                let raw = p.pointee.value.map { String(cString: $0) } ?? ""
                let option = CoreOption(key: k, definition: raw)
                options.append(option)
                optionValues[k] = option.values.first ?? ""
                p = p.advanced(by: 1)
            }
            return true
        case 17: // GET_VARIABLE_UPDATE
            data?.storeBytes(of: optionsChanged, as: Bool.self)
            optionsChanged = false
            return true
        case 18: return true // SET_SUPPORT_NO_GAME
        case 19: // GET_LIBRETRO_PATH
            data?.storeBytes(of: UnsafePointer(cString(corePath.path)), as: UnsafePointer<CChar>?.self); return true
        case 21: // SET_FRAME_TIME_CALLBACK
            frameTimeCallback = data?.assumingMemoryBound(to: retro_frame_time_callback.self).pointee; return true
        case 23: // GET_RUMBLE_INTERFACE
            // A no-op for now. Some cores (FreeJ2ME-Plus) call it every frame without
            // checking it exists, so answering "unsupported" crashes them.
            data?.storeBytes(of: cbSetRumble, as: (@convention(c) (UInt32, UInt32, UInt16) -> Bool).self)
            return true
        case 27: // GET_LOG_INTERFACE
            data?.assumingMemoryBound(to: retro_log_callback.self).pointee.log = arcadeglow_log_function(); return true
        case 32: // SET_SYSTEM_AV_INFO
            if let info = data?.assumingMemoryBound(to: retro_system_av_info.self).pointee { avInfo = info; onAVInfoChanged?() }
            return true
        case 37: // SET_GEOMETRY
            if let g = data?.assumingMemoryBound(to: retro_game_geometry.self).pointee { avInfo.geometry = g; onAVInfoChanged?() }
            return true
        case 38: // GET_USERNAME
            data?.storeBytes(of: UnsafePointer(cString("Player")), as: UnsafePointer<CChar>?.self); return true
        case 39: // GET_LANGUAGE (English)
            data?.storeBytes(of: UInt32(0), as: UInt32.self); return true
        case 47 | exp: // GET_AUDIO_VIDEO_ENABLE
            data?.storeBytes(of: Int32(3), as: Int32.self); return true
        case 49 | exp: // GET_FASTFORWARDING
            data?.storeBytes(of: isFastForwarding, as: Bool.self); return true
        case 50 | exp: // GET_TARGET_REFRESH_RATE
            data?.storeBytes(of: Float(60), as: Float.self); return true
        case 51 | exp: return true // GET_INPUT_BITMASKS
        case 61: // GET_INPUT_MAX_USERS
            data?.storeBytes(of: UInt32(4), as: UInt32.self); return true
        default:
            // Unknown or unsupported (core options v1/v2 included: answering false makes
            // cores fall back to SET_VARIABLES, which is all we need).
            return false
        }
    }
}

struct CoreOption: Identifiable, Hashable {
    let key: String
    let label: String
    let values: [String]
    var id: String { key }

    init(key: String, definition: String) {
        self.key = key
        // Format: "Description; value1|value2|value3"
        let parts = definition.components(separatedBy: "; ")
        label = parts.first ?? key
        values = parts.count > 1 ? parts.dropFirst().joined(separator: "; ").components(separatedBy: "|") : []
    }
}
