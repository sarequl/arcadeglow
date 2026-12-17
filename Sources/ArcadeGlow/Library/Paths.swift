import Foundation

enum Paths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ArcadeGlow", isDirectory: true)
        LegacyMigration.moveFolder(from: base.appendingPathComponent("Afterglow", isDirectory: true), to: dir)
        return dir.ensured()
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
        LegacyMigration.moveFolder(from: base.appendingPathComponent("Afterglow", isDirectory: true),
                                   to: base.appendingPathComponent("ArcadeGlow", isDirectory: true))
        return base.appendingPathComponent("ArcadeGlow/Artwork", isDirectory: true).ensured()
    }()

    /// RetroArch's own core folder. If the user already has RetroArch, reuse its cores.
    static let retroArchCores = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/RetroArch/cores", isDirectory: true)
}

/// The app used to be called Afterglow. Carry an existing install's games, saves,
/// cores and settings over once, so renaming costs users nothing.
enum LegacyMigration {
    static let oldDefaultsDomain = "dev.afterglow.Afterglow"
    static let doneKey = "migratedFromAfterglow"

    static func moveFolder(from old: URL, to new: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        try? fm.moveItem(at: old, to: new)
        rewriteLibraryKeys(in: new.appendingPathComponent("library.json"), oldRoot: old.path, newRoot: new.path)
    }

    /// library.json is keyed by absolute game path, so point the keys at the new folder.
    private static func rewriteLibraryKeys(in file: URL, oldRoot: String, newRoot: String) {
        guard let data = try? Data(contentsOf: file),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        var out: [String: Any] = [:]
        for (key, value) in dict {
            var k = key
            if k.hasPrefix(oldRoot + "/") { k = newRoot + k.dropFirst(oldRoot.count) }
            if k == "/afterglow/demo" { k = "/arcadeglow/demo" }
            out[k] = value
        }
        if let rewritten = try? JSONSerialization.data(withJSONObject: out) { try? rewritten.write(to: file, options: .atomic) }
    }

    /// Copy settings (folders, filters, volume…) from the old bundle id's defaults.
    static func migrateDefaults() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        if let old = defaults.persistentDomain(forName: oldDefaultsDomain) {
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: doneKey)
    }
}

extension URL {
    func ensured() -> URL {
        try? FileManager.default.createDirectory(at: self, withIntermediateDirectories: true)
        return self
    }
}
