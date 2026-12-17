import Foundation
import Observation

/// Finds, downloads and installs libretro cores. Cores come from libretro's
/// official nightly buildbot, built natively for Apple Silicon or Intel.
@MainActor @Observable
final class CoreManager {
    enum Status: Equatable {
        case missing
        case downloading(Double)
        case installed(URL)
        case failed(String)
    }

    private(set) var status: [String: Status] = [:]

    static var arch: String {
        #if arch(arm64)
        "arm64"
        #else
        "x86_64"
        #endif
    }

    /// Cores the buildbot doesn't carry for macOS, fetched from their own releases.
    static let customCoreURLs: [String: URL] = [
        "freej2me_plus": URL(string: "https://github.com/TASEmulators/freej2me-plus/releases/download/nightlies/freej2me_plus_libretro-nightly.zip")!,
    ]

    static func downloadURL(for core: String) -> URL {
        customCoreURLs[core] ?? URL(string: "https://buildbot.libretro.com/nightly/apple/osx/\(arch)/latest/\(core)_libretro.dylib.zip")!
    }

    init() { refresh() }

    func refresh() {
        let names = Set(GameSystem.all.flatMap(\.cores) + GameSystem.demo.cores)
        for name in names {
            if case .downloading = status[name] { continue }
            status[name] = locate(name).map { .installed($0) } ?? .missing
        }
    }

    func status(of core: String) -> Status { status[core] ?? .missing }

    func path(for core: String) -> URL? {
        if case .installed(let url) = status(of: core) { return url }
        return locate(core)
    }

    /// The first installed core for a system, honoring its preference order.
    func bestCore(for system: GameSystem) -> String? {
        system.cores.first { path(for: $0) != nil }
    }

    /// Extra system files some cores can't run without, unpacked into the BIOS folder.
    /// `folder` is what must exist afterwards; archives are .zip or .tar.gz.
    static let coreAssets: [String: (folder: String, url: URL)] = [
        "ppsspp": ("PPSSPP", URL(string: "https://buildbot.libretro.com/assets/system/PPSSPP.zip")!),
        // FreeJ2ME-Plus runs phone games on Java; this is its own trimmed runtime
        // (with the emulator jar inside), so nobody has to install Java.
        "freej2me_plus": ("freej2me_plus_libretro_runtime/\(javaPlatform)/bin/java",
                          URL(string: "https://github.com/TASEmulators/freej2me-plus/releases/download/nightlies/freej2me_plus_libretro_runtime_\(javaPlatform).tar.gz")!),
    ]

    static var javaPlatform: String {
        #if arch(arm64)
        "macos-arm64"
        #else
        "macos-x64"
        #endif
    }

    private func assetsPresent(for core: String) -> Bool {
        guard let a = Self.coreAssets[core] else { return true }
        return FileManager.default.fileExists(atPath: Paths.system.appendingPathComponent(a.folder).path)
    }

    private func locate(_ core: String) -> URL? {
        guard assetsPresent(for: core) else { return nil }
        let file = "\(core)_libretro.dylib"
        var candidates = [Paths.cores.appendingPathComponent(file), Paths.retroArchCores.appendingPathComponent(file)]
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Cores/\(file)") { candidates.insert(bundled, at: 0) }
        // Dev builds: `swift run` from the repo picks up the demo core from .build/cores.
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/cores/\(file)"))
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    func install(_ core: String) async {
        if case .downloading = status(of: core) { return }
        status[core] = .downloading(0)
        do {
            let zip = try await download(Self.downloadURL(for: core)) { [weak self] p in
                Task { @MainActor in self?.status[core] = .downloading(p) }
            }
            let dest = try await Task.detached { try Self.unzipCore(zip, named: core) }.value
            if let asset = Self.coreAssets[core], !assetsPresent(for: core) {
                let assetZip = try await download(asset.url) { [weak self] p in
                    Task { @MainActor in self?.status[core] = .downloading(0.5 + p / 2) }
                }
                let isTar = asset.url.path.hasSuffix(".tar.gz")
                try await Task.detached { try Self.unzip(assetZip, into: Paths.system, tar: isTar) }.value
            }
            status[core] = .installed(dest)
        } catch {
            status[core] = .failed(error.localizedDescription)
        }
    }

    func uninstall(_ core: String) {
        try? FileManager.default.removeItem(at: Paths.cores.appendingPathComponent("\(core)_libretro.dylib"))
        refresh()
    }

    private func download(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let delegate = ProgressDelegate(progress)
        let (tmp, response) = try await URLSession.shared.download(from: url, delegate: delegate)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.fileDoesNotExist, userInfo: [NSLocalizedDescriptionKey: "No \(Self.arch) download of this core was found."])
        }
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        try FileManager.default.moveItem(at: tmp, to: kept)
        return kept
    }

    nonisolated private static func unzip(_ zip: URL, into dir: URL, tar: Bool = false) throws {
        defer { try? FileManager.default.removeItem(at: zip) }
        let p = Process()
        if tar {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            p.arguments = ["-xzf", zip.path, "-C", dir.path]
        } else {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-x", "-k", zip.path, dir.path]
        }
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    }

    nonisolated private static func unzipCore(_ zip: URL, named core: String) throws -> URL {
        let fm = FileManager.default
        let out = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: out); try? fm.removeItem(at: zip) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, out.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
        let file = "\(core)_libretro.dylib"
        guard let found = fm.enumerator(at: out, includingPropertiesForKeys: nil)?
            .compactMap({ $0 as? URL }).first(where: { $0.lastPathComponent == file }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let dest = Paths.cores.appendingPathComponent(file)
        try? fm.removeItem(at: dest)
        try fm.moveItem(at: found, to: dest)
        return dest
    }
}

private final class ProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let onProgress: @Sendable (Double) -> Void
    init(_ p: @escaping @Sendable (Double) -> Void) { onProgress = p }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
