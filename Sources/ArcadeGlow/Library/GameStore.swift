import Foundation
import CryptoKit
import Observation

/// Installs catalog games: downloads the ROM, verifies its hash, installs the
/// emulator core it needs, and adds it to the library, all behind one button.
@MainActor @Observable
final class GameStore {
    enum State: Equatable {
        case available
        case working(String, Double?) // phase label, progress
        case installed
        case failed(String)
    }

    private(set) var states: [String: State] = [:]
    private let library: Library
    private let cores: CoreManager

    init(library: Library, cores: CoreManager) {
        self.library = library
        self.cores = cores
    }

    func state(of game: CatalogGame) -> State {
        if let s = states[game.id], s != .available { return s }
        return isReady(game) ? .installed : .available
    }

    /// Ready to play: ROM on disk and an emulator core for it.
    func isReady(_ game: CatalogGame) -> Bool {
        FileManager.default.fileExists(atPath: game.installedURL.path) && cores.bestCore(for: game.system) != nil
    }

    /// The library entry for an installed catalog game.
    func libraryGame(for game: CatalogGame) -> Game? {
        library.games.first { $0.url.standardizedFileURL == game.installedURL.standardizedFileURL }
    }

    func install(_ game: CatalogGame) async {
        if case .working = state(of: game) { return }
        do {
            if !FileManager.default.fileExists(atPath: game.installedURL.path) {
                states[game.id] = .working("Downloading", 0)
                let (tmp, response) = try await URLSession.shared.download(from: game.download, delegate: StoreProgress { [weak self] p in
                    Task { @MainActor in self?.states[game.id] = .working("Downloading", p) }
                })
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw StoreError("The author's download link isn't responding right now.")
                }
                states[game.id] = .working("Checking", nil)
                let data = try Data(contentsOf: tmp)
                let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard digest == game.sha256 else {
                    throw StoreError("The download didn't match the expected file, so it wasn't installed.")
                }
                let dest = game.installedURL
                try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: dest)
                try data.write(to: dest, options: .atomic)
            }

            if cores.bestCore(for: game.system) == nil {
                let core = game.system.defaultCore
                states[game.id] = .working("Installing emulator", nil)
                await cores.install(core)
                if case .failed(let message) = cores.status(of: core) { throw StoreError(message) }
            }

            await library.rescan()
            states[game.id] = .installed
        } catch {
            states[game.id] = .failed(error.localizedDescription)
        }
    }

    func uninstall(_ game: CatalogGame) async {
        try? FileManager.default.removeItem(at: game.installedURL)
        states[game.id] = .available
        await library.rescan()
    }
}

struct StoreError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

private final class StoreProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let onProgress: @Sendable (Double) -> Void
    init(_ p: @escaping @Sendable (Double) -> Void) { onProgress = p }
    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }
    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
