import Foundation
import Observation

struct Game: Identifiable, Hashable, Sendable {
    let url: URL
    let systemID: String
    let title: String
    let fileSize: Int64
    /// Local art from an EmulationStation gamelist.xml, if the folder has one.
    let localArt: URL?
    let blurb: String?
    /// For zipped ROMs: the file inside without its extension ("10-Yard Fight (Japan)").
    /// Download sites rename zips to slugs, but the inner name is usually the clean one.
    var romName: String? = nil

    var id: String { url.path }
    var system: GameSystem { GameSystem.byID[systemID] ?? GameSystem.all[0] }
    var isDemo: Bool { systemID == GameSystem.demo.id }
    /// Filename without extension; libretro-thumbnails keys off this.
    var baseName: String { url.deletingPathExtension().lastPathComponent }
    /// The best name to look up box art by.
    var artName: String { romName ?? baseName }

    static let demo = Game(url: URL(fileURLWithPath: "/arcadeglow/demo"), systemID: GameSystem.demo.id,
                           title: "Glowworm", fileSize: 0, localArt: nil,
                           blurb: "A tiny neon snake game built into ArcadeGlow, so you can test controls with zero ROMs.")

    /// "Super Thing (USA) (Rev 1) [!]" -> "Super Thing"
    static func cleanTitle(_ name: String) -> String {
        var t = name
        while let r = t.range(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, options: .regularExpression) { t.removeSubrange(r) }
        t = t.trimmingCharacters(in: .whitespaces)
        // All-lowercase download names: "castlevania-ii-usa", "prince_of_persia_240x320_186822".
        if !t.contains(" "), t.contains("-") || t.contains("_"), t == t.lowercased() {
            t = deslug(t.replacingOccurrences(of: "_", with: "-"))
        }
        t = t.replacingOccurrences(of: "_", with: " ")
        return t.isEmpty ? name : t
    }

    /// "castlevania-ii-belmont-s-revenge-usa-europe" -> "Castlevania II Belmont's Revenge"
    static func deslug(_ slug: String) -> String {
        // Phone game sites tack on the screen size and a download id.
        var words = slug.split(separator: "-").map(String.init).filter {
            $0.range(of: #"^\d{2,4}x\d{2,4}$"#, options: .regularExpression) == nil
        }
        while words.count > 2, let last = words.last, last.count >= 4, last.allSatisfy(\.isNumber) { words.removeLast() }
        let tags: Set<String> = ["usa", "europe", "japan", "world", "asia", "korea", "brazil", "france", "germany", "spain",
                                 "italy", "en", "fr", "de", "es", "it", "ja", "rev", "a", "b", "1", "2", "proto", "beta", "unl"]
        // Drop trailing region / language / revision tags, but keep at least two words.
        while words.count > 2, let last = words.last, tags.contains(last) { words.removeLast() }
        var out: [String] = []
        for w in words {
            if w == "s", !out.isEmpty { out[out.count - 1] += "'s"; continue }
            let roman = w.allSatisfy { "ivx".contains($0) } && w.count <= 4
            let small: Set<String> = ["of", "the", "and", "a", "an", "in", "on", "to", "for", "vs"]
            if !out.isEmpty, small.contains(w) { out.append(w); continue }
            // Short leftovers are usually abbreviations: "sa", "dx", "3d".
            let abbreviation = !out.isEmpty && w.count <= 2 && w.contains(where: \.isLetter)
            out.append(roman || abbreviation ? w.uppercased() : w.prefix(1).uppercased() + w.dropFirst())
        }
        return out.joined(separator: " ")
    }
}

/// Per-game data we own: favorites, play history.
struct GameMeta: Codable, Sendable {
    var favorite = false
    var lastPlayed: Date?
    var playSeconds: Double = 0
}

@MainActor @Observable
final class Library {
    private(set) var games: [Game] = []
    private(set) var isScanning = false
    var folders: [URL] = [] { didSet { saveFolders(); watchFolders() } }
    private(set) var meta: [String: GameMeta] = [:]
    @ObservationIgnored private var watcher: FolderWatcher?
    /// A change arrived mid-scan; scan once more when this one ends.
    @ObservationIgnored private var rescanQueued = false
    @ObservationIgnored private var scanTask: Task<Void, Never>?

    private let foldersKey = "libraryFolders"

    init() {
        folders = (UserDefaults.standard.stringArray(forKey: foldersKey) ?? []).map { URL(fileURLWithPath: $0) }
        if let data = try? Data(contentsOf: Paths.libraryFile),
           let decoded = try? JSONDecoder().decode([String: GameMeta].self, from: data) {
            meta = decoded
        }
        watcher = FolderWatcher { [weak self] in Task { await self?.rescan() } }
        watchFolders()
    }

    private func watchFolders() {
        watcher?.watch([Paths.games] + folders)
    }

    // MARK: Queries

    var systemsPresent: [GameSystem] {
        let ids = Set(games.map(\.systemID))
        return GameSystem.all.filter { ids.contains($0.id) }
    }

    func count(for system: GameSystem) -> Int { games.lazy.filter { $0.systemID == system.id }.count }

    var recent: [Game] {
        let pool = games + [Game.demo]
        return pool.filter { meta[$0.id]?.lastPlayed != nil }
            .sorted { (meta[$0.id]?.lastPlayed ?? .distantPast) > (meta[$1.id]?.lastPlayed ?? .distantPast) }
    }

    var favorites: [Game] { games.filter { meta[$0.id]?.favorite == true } }

    func isFavorite(_ g: Game) -> Bool { meta[g.id]?.favorite == true }

    func toggleFavorite(_ g: Game) {
        meta[g.id, default: GameMeta()].favorite.toggle()
        persistMeta()
    }

    func markPlayed(_ g: Game, seconds: Double) {
        meta[g.id, default: GameMeta()].lastPlayed = Date()
        meta[g.id, default: GameMeta()].playSeconds += seconds
        persistMeta()
    }

    // MARK: Folders

    func add(folder: URL) {
        guard !folders.contains(folder) else { return }
        folders.append(folder)
        Task { await rescan() }
    }

    func remove(folder: URL) {
        folders.removeAll { $0 == folder }
        Task { await rescan() }
    }

    /// Overlapping calls fold into the running scan, which goes round once more;
    /// every caller returns only after a scan that started after its call.
    func rescan() async {
        if let scanTask {
            rescanQueued = true
            await scanTask.value
            return
        }
        let task = Task { @MainActor in
            isScanning = true
            repeat {
                rescanQueued = false
                let roots = [Paths.games] + folders
                games = await Task.detached(priority: .userInitiated) { Scanner.scan(roots) }.value
            } while rescanQueued
            isScanning = false
            scanTask = nil
        }
        scanTask = task
        await task.value
    }

    private func saveFolders() {
        UserDefaults.standard.set(folders.map(\.path), forKey: foldersKey)
    }

    private func persistMeta() {
        let snapshot = meta
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: Paths.libraryFile, options: .atomic) }
        }
    }
}

/// Walks ROM folders. Understands the common EmulationStation layout:
/// `roms/<system>/Game.ext` plus optional `gamelist.xml` and `images/`.
enum Scanner {
    private static let skipDirs: Set<String> = ["images", "media", "snap", "snaps", "videos", "manuals", "boxart",
                                                "screenshots", "bios", "saves", "states", "backup", "themes", "downloaded_images"]

    static func scan(_ roots: [URL]) -> [Game] {
        var results: [Game] = []
        var seen = Set<String>()
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .isHiddenKey]

        for root in roots {
            var gamelists: [URL: [String: GamelistEntry]] = [:]
            guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var cueReferenced = Set<String>()
            var candidates: [(URL, Int64)] = []

            for case let url as URL in walker {
                let values = try? url.resourceValues(forKeys: Set(keys))
                if values?.isDirectory == true {
                    if skipDirs.contains(url.lastPathComponent.lowercased()) { walker.skipDescendants() }
                    continue
                }
                let ext = url.pathExtension.lowercased()
                if ext == "cue" || ext == "m3u" {
                    // Hide the .bin tracks a cue sheet points at.
                    if let text = try? String(contentsOf: url, encoding: .utf8) {
                        for line in text.split(whereSeparator: \.isNewline) {
                            if let r = line.range(of: #""[^"]+""#, options: .regularExpression) {
                                let name = line[r].dropFirst().dropLast()
                                cueReferenced.insert(url.deletingLastPathComponent().appendingPathComponent(String(name)).standardizedFileURL.path)
                            } else if ext == "m3u", !line.hasPrefix("#") {
                                cueReferenced.insert(url.deletingLastPathComponent().appendingPathComponent(String(line)).standardizedFileURL.path)
                            }
                        }
                    }
                }
                candidates.append((url, Int64(values?.fileSize ?? 0)))
            }

            for (url, size) in candidates {
                let path = url.standardizedFileURL.path
                guard !cueReferenced.contains(path), !seen.contains(path) else { continue }
                let archiveExt = url.pathExtension.lowercased()
                let zipContents = archiveExt == "zip" ? ZipPeek.names(in: url)
                    : archiveExt == "7z" ? ZipPeek.sevenZipNames(in: url) : []
                guard let system = GameSystem.detect(url: url, zipContents: zipContents) else { continue }
                // One console ROM inside the zip: its name is the real title.
                let roms = zipContents.filter { system.extensions.contains(($0 as NSString).pathExtension.lowercased()) }
                let romName = system.id == "arcade" || roms.count != 1 ? nil
                    : ((roms[0] as NSString).lastPathComponent as NSString).deletingPathExtension
                seen.insert(path)

                let dir = url.deletingLastPathComponent()
                if gamelists[dir] == nil { gamelists[dir] = Gamelist.load(in: dir) }
                let entry = gamelists[dir]?[url.lastPathComponent]
                let catalog = Catalog.entry(for: url)
                let title = catalog?.title ?? entry?.name ?? Game.cleanTitle(romName ?? url.deletingPathExtension().lastPathComponent)
                results.append(Game(url: url, systemID: system.id, title: title, fileSize: size,
                                    localArt: entry?.image, blurb: catalog?.blurb ?? entry?.desc, romName: romName))
            }
        }
        return results.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
}

struct GamelistEntry { var name: String?; var image: URL?; var desc: String? }

/// Minimal EmulationStation gamelist.xml reader.
final class Gamelist: NSObject, XMLParserDelegate {
    private var entries: [String: GamelistEntry] = [:]
    private var current: GamelistEntry?
    private var currentPath: String?
    private var text = ""
    private let dir: URL

    private init(dir: URL) { self.dir = dir }

    static func load(in dir: URL) -> [String: GamelistEntry] {
        let file = dir.appendingPathComponent("gamelist.xml")
        guard let parser = XMLParser(contentsOf: file) else { return [:] }
        let g = Gamelist(dir: dir)
        parser.delegate = g
        parser.parse()
        return g.entries
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if name == "game" { current = GamelistEntry(); currentPath = nil }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "path": currentPath = value
        case "name": current?.name = value.isEmpty ? nil : value
        case "desc": current?.desc = value.isEmpty ? nil : value
        case "image", "thumbnail":
            if current?.image == nil, !value.isEmpty {
                let url = dir.appendingPathComponent(value).standardizedFileURL
                if FileManager.default.fileExists(atPath: url.path) { current?.image = url }
            }
        case "game":
            if let p = currentPath, let c = current {
                entries[URL(fileURLWithPath: p).lastPathComponent] = c
            }
            current = nil
        default: break
        }
    }
}
