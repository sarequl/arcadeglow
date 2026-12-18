import AppKit

/// Box art: gamelist.xml images first, then libretro-thumbnails (cached on disk).
actor ArtworkStore {
    static let shared = ArtworkStore()
    private let memory = NSCache<NSString, NSImage>()
    private var misses = Set<String>()
    private var inflight: [String: Task<NSImage?, Never>] = [:]
    private var indexes: [String: Task<[String], Never>] = [:]

    static var remoteEnabled: Bool {
        UserDefaults.standard.object(forKey: "fetchArtwork") as? Bool ?? true
    }

    /// Drop cached results so the next lookup sees a new cover.
    func forget(_ game: Game) {
        memory.removeObject(forKey: game.id as NSString)
        misses.remove(game.id)
    }

    static func snapshotURL(for game: Game) -> URL {
        let name = "snap-\(game.systemID)-\(game.baseName).png".replacingOccurrences(of: "/", with: "_")
        return Paths.artworkCache.appendingPathComponent(name)
    }

    func image(for game: Game) async -> NSImage? {
        let key = game.id
        if let img = memory.object(forKey: key as NSString) { return img }
        if misses.contains(key) { return nil }
        if let t = inflight[key] { return await t.value }
        let task = Task<NSImage?, Never> { await Self.resolve(game) }
        inflight[key] = task
        let img = await task.value
        inflight[key] = nil
        if let img { memory.setObject(img, forKey: key as NSString) } else { misses.insert(key) }
        return img
    }

    /// Art for a catalog entry (store cards), cached like box art.
    func image(for entry: CatalogGame) async -> NSImage? {
        let key = "catalog:" + entry.id
        if let img = memory.object(forKey: key as NSString) { return img }
        guard let url = entry.art else { return nil }
        let cached = Paths.artworkCache.appendingPathComponent("catalog-\(entry.id).png")
        var img = NSImage(contentsOf: cached)
        if img == nil, let (data, response) = try? await URLSession.shared.data(from: url),
           (response as? HTTPURLResponse)?.statusCode == 200, let fetched = NSImage(data: data) {
            img = Self.crop(fetched, entry.artCrop)
            if let png = img?.tiffRepresentation.flatMap({ NSBitmapImageRep(data: $0) })?.representation(using: .png, properties: [:]) {
                try? png.write(to: cached)
            }
        }
        if let img { memory.setObject(img, forKey: key as NSString) }
        return img
    }

    private static func crop(_ image: NSImage, _ rect: CGRect?) -> NSImage {
        guard let rect, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let r = CGRect(x: rect.minX * w, y: rect.minY * h, width: rect.width * w, height: rect.height * h).integral
        guard let cut = cg.cropping(to: r) else { return image }
        return NSImage(cgImage: cut, size: NSSize(width: cut.width, height: cut.height))
    }

    private static func resolve(_ game: Game) async -> NSImage? {
        if let local = game.localArt, let img = NSImage(contentsOf: local) { return img }
        if let entry = Catalog.entry(for: game.url) { return await ArtworkStore.shared.image(for: entry) }
        guard !game.isDemo else { return nil }
        // Fallbacks, best first: a captured title screen, then a phone game's own icon.
        func fallback() -> NSImage? {
            if let snap = NSImage(contentsOf: snapshotURL(for: game)) { return snap }
            if game.systemID == "j2me" { return JarIcon.cover(for: game) }
            return nil
        }
        guard !game.system.thumbnailDB.isEmpty else { return fallback() }

        let cacheName = "\(game.systemID)-\(game.baseName).png".replacingOccurrences(of: "/", with: "_")
        let cached = Paths.artworkCache.appendingPathComponent(cacheName)
        let miss = cached.appendingPathExtension("miss2")
        if let img = NSImage(contentsOf: cached) { return img }
        if FileManager.default.fileExists(atPath: miss.path) { return fallback() }
        guard remoteEnabled else { return fallback() }

        do {
            // 1. The exact name (clean No-Intro names, or the ROM inside a zip).
            if let url = remoteURL(game.system, name: game.artName), let data = try await fetch(url) {
                try? data.write(to: cached)
                return NSImage(data: data)
            }
            // 2. Renamed files ("castlevania-ii-belmont-s-revenge-usa.zip", "dino.zip"):
            //    match against the list of every box art name for the system.
            let names = await ArtworkStore.shared.boxartNames(for: game.system)
            if !names.isEmpty {
                let candidates = [game.artName, game.baseName, game.title]
                if let match = candidates.lazy.compactMap({ ThumbnailMatcher.best($0, in: names) }).first,
                   let url = remoteURL(game.system, name: match), let data = try await fetch(url) {
                    try? data.write(to: cached)
                    return NSImage(data: data)
                }
                FileManager.default.createFile(atPath: miss.path, contents: nil)
            }
            return fallback()
        } catch {
            return fallback() // offline: try the network again next launch
        }
    }

    private static func fetch(_ url: URL) async throws -> Data? {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, NSImage(data: data) != nil else { return nil }
        return data
    }

    /// Every box art name in a system's libretro-thumbnails repo, cached on disk for a week.
    /// Two GitHub API calls per system (root listing, then the Named_Boxarts tree).
    func boxartNames(for system: GameSystem) async -> [String] {
        let repo = system.thumbnailDB.replacingOccurrences(of: " ", with: "_")
        if let t = indexes[repo] { return await t.value }
        let task = Task<[String], Never> { await Self.loadIndex(repo) }
        indexes[repo] = task
        return await task.value
    }

    private static func loadIndex(_ repo: String) async -> [String] {
        let file = Paths.artworkCache.appendingPathComponent("index-\(repo).json")
        let fresh = ((try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate)
            .map { Date().timeIntervalSince($0) < 7 * 86_400 } ?? false
        if fresh, let data = try? Data(contentsOf: file), let names = try? JSONDecoder().decode([String].self, from: data) {
            return names
        }
        struct Entry: Decodable { let name: String?; let path: String?; let sha: String }
        struct Tree: Decodable { let tree: [Entry] }
        func get<T: Decodable>(_ url: String, as: T.Type) async -> T? {
            guard let u = URL(string: url) else { return nil }
            var req = URLRequest(url: u)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }
        let api = "https://api.github.com/repos/libretro-thumbnails/\(repo)"
        guard let root = await get("\(api)/contents/", as: [Entry].self),
              let boxarts = root.first(where: { $0.name == "Named_Boxarts" }),
              let tree = await get("\(api)/git/trees/\(boxarts.sha)", as: Tree.self) else {
            // Rate-limited or offline: use a stale list if there is one.
            return (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        }
        let names = tree.tree.compactMap(\.path).filter { $0.hasSuffix(".png") }.map { String($0.dropLast(4)) }
        if let data = try? JSONEncoder().encode(names) { try? data.write(to: file) }
        return names
    }

    /// libretro-thumbnails on GitHub: one repo per system ("Sony - PlayStation" ->
    /// "Sony_-_PlayStation"); filenames swap these characters for underscores.
    /// (thumbnails.libretro.com used to mirror this but now serves an empty index.)
    static func remoteURL(_ system: GameSystem, name rawName: String) -> URL? {
        let name = rawName.map { "&*/:`<>?\\|".contains($0) ? "_" : String($0) }.joined()
        let repo = system.thumbnailDB.replacingOccurrences(of: " ", with: "_")
        let path = "/libretro-thumbnails/\(repo)/master/Named_Boxarts/\(name).png"
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "&+"))) else { return nil }
        return URL(string: "https://raw.githubusercontent.com\(encoded)")
    }
}

/// Fuzzy match between a renamed ROM ("bart-simpson-s-escape-from-camp-deadly-usa-europe")
/// and libretro-thumbnails names ("Bart Simpson's Escape from Camp Deadly (USA, Europe)").
enum ThumbnailMatcher {
    private static let noise: Set<String> = ["the", "and", "a", "of"]
    private static let roman = ["ii": "2", "iii": "3", "iv": "4", "v": "5", "vi": "6", "vii": "7", "viii": "8"]

    static func words(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "&", with: " and ")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            .filter { !noise.contains($0) }
            .map { roman[$0] ?? $0 }
    }

    /// Picks the thumbnail whose title matches the most leading words of the query.
    /// Titles compare with spaces removed ("burger time" = "BurgerTime"), a title may
    /// drop its subtitle ("abadox" = "Abadox - The Deadly Inner War"), and leftover
    /// query words (region, revision) break ties against the name's tags.
    static func best(_ query: String, in names: [String]) -> String? {
        let q = words(query)
        guard !q.isEmpty else { return nil }
        var prefixes: [String: Int] = [:]   // joined first k words -> k
        for k in 1...q.count { prefixes[q.prefix(k).joined()] = k }

        var best: (name: String, score: Int)?
        for name in names {
            let main = name.split(separator: "(", maxSplits: 1).first.map(String.init) ?? name
            let head = main.components(separatedBy: " - ").first ?? main
            let tags = Set(words(String(name.dropFirst(main.count))))
            for (part, penalty) in [(main, 0), (head, 50)] {
                guard let k = prefixes[words(part).joined()] else { continue }
                let rest = Set(q.dropFirst(k))
                var score = k * 100 - penalty + rest.intersection(tags).count * 10 - tags.subtracting(rest).count
                if rest.isEmpty { score += tags.contains("usa") ? 3 : tags.contains("world") ? 2 : tags.contains("europe") ? 1 : 0 }
                if best == nil || score > best!.score { best = (name, score) }
                break
            }
        }
        // The matched title has to cover at least half of the query (most of what's left is tags).
        guard let b = best, (b.score + 50) / 100 * 2 >= min(q.count, 4) else { return nil }
        return b.name
    }
}
