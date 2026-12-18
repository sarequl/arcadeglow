import AppKit
import Observation
import os

enum DisplayFilter: Int, CaseIterable, Identifiable, Codable {
    case pixel = 0, scanlines, crt, lcd
    var id: Int { rawValue }
    var label: String {
        switch self { case .pixel: "Pixel"; case .scanlines: "Scanlines"; case .crt: "CRT"; case .lcd: "LCD" }
    }
    var symbol: String {
        switch self { case .pixel: "square.grid.3x3"; case .scanlines: "line.3.horizontal"; case .crt: "tv"; case .lcd: "rectangle.split.3x3" }
    }
    /// Handhelds look best on the LCD grid, TVs on CRT.
    static func preferred(for system: GameSystem) -> DisplayFilter {
        ["gb", "gbc", "gba", "gamegear", "ngp", "ws", "j2me"].contains(system.id) ? .lcd : .crt
    }
}

struct SaveSlot: Identifiable {
    let index: Int
    let date: Date?
    let thumbnail: NSImage?
    var id: Int { index }
}

/// One running game. Owns the emulation thread; everything public is main-actor.
@MainActor @Observable
final class EmulatorSession {
    enum Phase: Equatable { case loading, running, failed(String) }

    let game: Game
    let coreName: String
    private(set) var phase: Phase = .loading
    var isPaused = false { didSet { runner.setPaused(isPaused); InputHub.shared.releaseAll() } }
    var isFastForwarding = false { didSet { runner.setFastForward(isFastForwarding) } }
    var filter: DisplayFilter
    var integerScale: Bool = UserDefaults.standard.bool(forKey: "integerScale")
    private(set) var fps: Double = 0
    private(set) var aspect: Double = 4.0 / 3.0
    private(set) var coreLabel = ""
    private(set) var toast: String?
    private(set) var slots: [SaveSlot] = []
    var selectedSlot = 1
    /// Java phone games only: FreeJ2ME's frame cap, which sets how fast most of them run.
    private(set) var phoneFPS: String?
    static let phoneFPSChoices = ["10", "15", "20", "25", "30", "40", "50", "60", "Auto"]
    /// Java games get a speed row, and lose save states: FreeJ2ME runs each game in a separate
    /// Java process it can't snapshot. The game's own saves still work.
    var menuItems: [MenuItem] {
        let phone = phoneFPS != nil
        return MenuItem.allCases.filter { item in
            switch item {
            case .speed: phone
            case .save, .load: !phone
            default: true
            }
        }
    }

    private let runner = EmuRunner()
    private let started = Date()
    private var toastTask: Task<Void, Never>?
    private var coverTask: Task<Void, Never>?
    var frameBuffer: FrameBuffer { runner.frameBuffer }

    init(game: Game, coreName: String) {
        self.game = game
        self.coreName = coreName
        let key = "filter.\(game.systemID)"
        filter = (UserDefaults.standard.object(forKey: key) as? Int).flatMap(DisplayFilter.init) ?? .preferred(for: game.system)
        if game.systemID == "j2me" {
            // Phones of the era drew 15-30 frames a second, and many games advance one step per frame.
            phoneFPS = UserDefaults.standard.string(forKey: "j2meFPS.\(game.id)") ?? "30"
        }
    }

    var playedSeconds: Double { Date().timeIntervalSince(started) }

    func start(corePath: URL) {
        let game = self.game
        let coreName = self.coreName
        let startOptions = phoneFPS.map { ["freej2me_fps": $0] } ?? [:]
        InputHub.shared.phoneMode = game.systemID == "j2me"
        let saveDir = Paths.saves.appendingPathComponent(game.systemID, isDirectory: true).ensured()
        let srm = saveDir.appendingPathComponent(game.baseName + ".srm")
        runner.onFPS = { [weak self] v in Task { @MainActor in self?.fps = v } }
        runner.onMessage = { [weak self] m in Task { @MainActor in self?.show(m) } }
        runner.onAspect = { [weak self] a in Task { @MainActor in self?.aspect = a } }
        let fb = runner.frameBuffer
        runner.start(
            make: {
                let core = try LibretroCore(path: corePath, systemDirectory: Paths.system, saveDirectory: saveDir, frameBuffer: fb)
                core.optionOverrides.merge(startOptions) { _, new in new }
                let content = game.isDemo ? nil : try ContentPreparer.prepare(game, coreName: coreName)
                try core.loadGame(at: content)
                if let data = try? Data(contentsOf: srm) { core.writeSaveRAM(data) }
                return core
            },
            saveRAM: srm,
            ready: { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    switch result {
                    case .success(let info):
                        self.coreLabel = info.label
                        self.aspect = info.aspect
                        self.phase = .running
                        self.captureCoverIfMissing()
                        self.refreshSlots()
                    case .failure(let error):
                        self.phase = .failed(error.localizedDescription)
                    }
                }
            })
        runner.setVolume(Float(UserDefaults.standard.object(forKey: "volume") as? Double ?? 1))
    }

    func stop() {
        coverTask?.cancel()
        runner.stop()
    }

    func setFilter(_ f: DisplayFilter) {
        filter = f
        UserDefaults.standard.set(f.rawValue, forKey: "filter.\(game.systemID)")
    }

    func stepPhoneFPS(by step: Int) {
        guard let current = phoneFPS else { return }
        let all = Self.phoneFPSChoices
        let i = ((all.firstIndex(of: current) ?? 4) + step + all.count) % all.count
        let value = all[i]
        phoneFPS = value
        UserDefaults.standard.set(value, forKey: "j2meFPS.\(game.id)")
        runner.enqueue { $0.setOption("freej2me_fps", value) }
    }

    static func phoneFPSLabel(_ v: String) -> String { v == "Auto" ? "MAX" : "\(v) FPS" }

    func reset() {
        runner.enqueue { $0.reset() }
        show("Reset")
    }

    // MARK: Save states

    private func stateURL(_ slot: Int) -> URL {
        Paths.states.appendingPathComponent(game.systemID, isDirectory: true).ensured()
            .appendingPathComponent("\(game.baseName).state\(slot)")
    }

    func saveState(slot: Int? = nil) {
        let slot = slot ?? selectedSlot
        let url = stateURL(slot)
        let phone = phoneFPS != nil
        runner.enqueue { [weak self] core in
            guard let data = core.serializeState() else {
                Task { @MainActor in self?.show(phone ? "Phone games save from their own menu" : "This core can't save states") }
                return
            }
            try? data.write(to: url, options: .atomic)
            if let png = core.frameBuffer.snapshot().flatMap(Self.png) {
                try? png.write(to: url.appendingPathExtension("png"))
            }
            Task { @MainActor in self?.show("Saved to slot \(slot)"); self?.refreshSlots() }
        }
    }

    func loadState(slot: Int? = nil) {
        let slot = slot ?? selectedSlot
        if phoneFPS != nil { show("Phone games save from their own menu"); return }
        guard let data = try? Data(contentsOf: stateURL(slot)) else { show("Slot \(slot) is empty"); return }
        runner.enqueue { [weak self] core in
            let ok = core.unserializeState(data)
            Task { @MainActor in self?.show(ok ? "Loaded slot \(slot)" : "Couldn't load slot \(slot)") }
        }
    }

    func refreshSlots() {
        slots = (1...4).map { i in
            let url = stateURL(i)
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return SaveSlot(index: i, date: date, thumbnail: NSImage(contentsOf: url.appendingPathExtension("png")))
        }
    }

    /// Games with no box art (phone games, unmatched ROMs) get a cover from their own
    /// screen: the first non-blank frame after ~12 s of play, usually the title screen.
    private func captureCoverIfMissing() {
        let game = self.game
        guard !game.isDemo else { return }
        let target = ArtworkStore.snapshotURL(for: game)
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        coverTask = Task { [weak self] in
            // A phone game's icon is only a stand-in, so those always get a capture.
            if game.systemID != "j2me", await ArtworkStore.shared.image(for: game) != nil { return }
            var played = 0
            while played < 60 {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.phase == .running else { return }
                if self.isPaused { continue }
                played += 1
                guard played >= 12, let shot = self.frameBuffer.snapshot(), Self.hasContent(shot.pixels),
                      let data = Self.png(shot) else { continue }
                try? data.write(to: target, options: .atomic)
                await ArtworkStore.shared.forget(game)
                NotificationCenter.default.post(name: .artworkChanged, object: game.id)
                return
            }
        }
    }

    /// Rejects black or near-uniform frames (loading screens, fades).
    nonisolated private static func hasContent(_ pixels: [UInt32]) -> Bool {
        guard !pixels.isEmpty else { return false }
        var sum = 0.0, sumSq = 0.0, n = 0.0
        for i in stride(from: 0, to: pixels.count, by: 37) {
            let p = pixels[i]
            let l = 0.3 * Double((p >> 16) & 0xFF) + 0.59 * Double((p >> 8) & 0xFF) + 0.11 * Double(p & 0xFF)
            sum += l; sumSq += l * l; n += 1
        }
        let mean = sum / n
        return mean > 18 && (sumSq / n - mean * mean).squareRoot() > 20
    }

    nonisolated private static func png(_ shot: (pixels: [UInt32], width: Int, height: Int)) -> Data? {
        var pixels = shot.pixels
        return pixels.withUnsafeMutableBytes { raw -> Data? in
            guard let ctx = CGContext(data: raw.baseAddress, width: shot.width, height: shot.height, bitsPerComponent: 8,
                                      bytesPerRow: shot.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                  let img = ctx.makeImage() else { return nil }
            return NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
        }
    }

    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { self?.toast = nil }
        }
    }
}

/// Unpacks zipped console ROMs so cores that can't read zips still work.
enum ContentPreparer {
    static func prepare(_ game: Game, coreName: String) throws -> URL {
        let ext = game.url.pathExtension.lowercased()
        if game.systemID == "arcade", ext == "zip", coreName.hasPrefix("fbneo") {
            return try ArcadeSets.stage(game.url)
        }
        guard ext == "zip" || ext == "7z", game.systemID != "arcade" else { return game.url }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("arcadeglow-content/\(UUID().uuidString)", isDirectory: true).ensured()
        let p = Process()
        if ext == "7z" {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tar") // bsdtar reads 7z
            p.arguments = ["-xf", game.url.path, "-C", out.path]
        } else {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-x", "-k", game.url.path, out.path]
        }
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CoreError.noRom("Couldn't unpack \(game.url.lastPathComponent).") }
        let files = (FileManager.default.enumerator(at: out, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .filter { !$0.hasDirectoryPath }
        // Pick by the system's own preference order, so a PS1 set opens its .cue, not a track .bin.
        let ranked = game.system.extensions.lazy.compactMap { e in files.first { $0.pathExtension.lowercased() == e } }
        guard let rom = ranked.first ?? files.first else {
            throw CoreError.noRom("That zip doesn't contain a \(game.system.shortName) ROM.")
        }
        return rom
    }
}

/// The dedicated emulation thread: paces retro_run to the core's frame rate,
/// nudged by audio buffer fill so sound never starves or drifts.
final class EmuRunner: @unchecked Sendable {
    struct ReadyInfo { let label: String; let aspect: Double }

    private var lock = os_unfair_lock()
    private var commands: [(LibretroCore) -> Void] = []
    private var paused = false, fastForward = false, stopRequested = false
    private var volume: Float = 1
    private var thread: Thread?
    let frameBuffer = FrameBuffer()

    var onFPS: ((Double) -> Void)?
    var onMessage: ((String) -> Void)?
    var onAspect: ((Double) -> Void)?

    func enqueue(_ cmd: @escaping (LibretroCore) -> Void) { locked { commands.append(cmd) } }
    func setPaused(_ v: Bool) { locked { paused = v } }
    func setFastForward(_ v: Bool) { locked { fastForward = v } }
    func setVolume(_ v: Float) { locked { volume = v } }
    func stop() { locked { stopRequested = true } }

    private func locked<T>(_ body: () -> T) -> T {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        return body()
    }

    func start(make: @escaping () throws -> LibretroCore, saveRAM: URL, ready: @escaping (Result<ReadyInfo, Error>) -> Void) {
        let t = Thread { [self] in self.run(make: make, saveRAM: saveRAM, ready: ready) }
        t.name = "ArcadeGlow Emulation"
        t.qualityOfService = .userInteractive
        t.stackSize = 16 << 20 // some cores recurse deeply
        thread = t
        t.start()
    }

    private func run(make: () throws -> LibretroCore, saveRAM: URL, ready: (Result<ReadyInfo, Error>) -> Void) {
        let core: LibretroCore
        do { core = try make() } catch { ready(.failure(error)); return }
        core.onMessage = { [weak self] in self?.onMessage?($0) }
        core.onAVInfoChanged = { [weak self, unowned core] in self?.onAspect?(core.aspectRatio) }

        let audio = AudioOutput(sampleRate: core.sampleRate)
        audio.volume = locked { volume }
        core.audioSink = audio.ring
        audio.start()
        ready(.success(ReadyInfo(label: "\(core.libraryName) \(core.libraryVersion)", aspect: core.aspectRatio)))

        var info = mach_timebase_info_data_t(); mach_timebase_info(&info)
        func nanos() -> UInt64 { mach_absolute_time() * UInt64(info.numer) / UInt64(info.denom) }
        func sleepUntil(_ ns: UInt64) { mach_wait_until(ns * UInt64(info.denom) / UInt64(info.numer)) }

        var next = nanos()
        var frames = 0
        var fpsWindow = nanos()
        var lastSRAMSave = nanos()
        var lastSRAM = core.readSaveRAM()

        func flushSRAM() {
            guard let data = core.readSaveRAM(), data != lastSRAM else { return }
            try? data.write(to: saveRAM, options: .atomic)
            lastSRAM = data
        }

        while true {
            let (cmds, isPaused, ff, quit) = locked { () -> ([(LibretroCore) -> Void], Bool, Bool, Bool) in
                let c = commands; commands.removeAll()
                return (c, paused, fastForward, stopRequested)
            }
            cmds.forEach { $0(core) }
            if quit { break }

            if isPaused {
                audio.ring.clear()
                Thread.sleep(forTimeInterval: 0.016)
                next = nanos()
                continue
            }

            core.isFastForwarding = ff
            let runs = ff ? 4 : 1
            for _ in 0..<runs { core.runFrame() }
            frames += runs

            let now = nanos()
            if now - fpsWindow >= 1_000_000_000 {
                onFPS?(Double(frames) * 1e9 / Double(now - fpsWindow))
                frames = 0; fpsWindow = now
            }
            if now - lastSRAMSave > 10_000_000_000 { flushSRAM(); lastSRAMSave = now }

            // Proportional rate control around a ~35% full audio buffer.
            let fill = audio.ring.fill
            let correction = ff ? 1.0 : 1.0 + (fill - 0.35) * 0.05
            let period = UInt64(1e9 / core.fps * correction)
            next += period
            if next + 100_000_000 < now { next = now } // fell far behind: resync, don't spiral
            if next > now { sleepUntil(next) }
        }

        flushSRAM()
        audio.stop()
        _ = core // deinit (unload + dlclose) happens here, on this thread
    }
}
