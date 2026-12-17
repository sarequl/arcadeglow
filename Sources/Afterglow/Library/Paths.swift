import Foundation

enum Paths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Afterglow", isDirectory: true).ensured()
    }()
    static let cores = support.appendingPathComponent("Cores", isDirectory: true).ensured()
    /// Drop BIOS files here (e.g. scph5501.bin for PlayStation).
    static let system = support.appendingPathComponent("System", isDirectory: true).ensured()
    static let saves = support.appendingPathComponent("Saves", isDirectory: true).ensured()
    static let states = support.appendingPathComponent("States", isDirectory: true).ensured()
    static let libraryFile = support.appendingPathComponent("library.json")
    /// Games installed from the Free Games catalog, one folder per system.
    static let games = support.appendingPathComponent("Games", isDirectory: true).ensured()

    static let artworkCache: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Afterglow/Artwork", isDirectory: true).ensured()
    }()

    /// RetroArch's own core folder. If the user already has RetroArch, reuse its cores.
    static let retroArchCores = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/RetroArch/cores", isDirectory: true)
}

extension URL {
    func ensured() -> URL {
        try? FileManager.default.createDirectory(at: self, withIntermediateDirectories: true)
        return self
    }
}
