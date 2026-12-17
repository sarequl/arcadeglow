import AppKit

/// Box art: gamelist.xml images first, then libretro-thumbnails (cached on disk).
actor ArtworkStore {
    static let shared = ArtworkStore()
    private let memory = NSCache<NSString, NSImage>()
    private var misses = Set<String>()
    private var inflight: [String: Task<NSImage?, Never>] = [:]

    static var remoteEnabled: Bool {
        UserDefaults.standard.object(forKey: "fetchArtwork") as? Bool ?? true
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

    private static func resolve(_ game: Game) async -> NSImage? {
        if let local = game.localArt, let img = NSImage(contentsOf: local) { return img }
        guard !game.isDemo, !game.system.thumbnailDB.isEmpty else { return nil }

        let cacheName = "\(game.systemID)-\(game.baseName).png".replacingOccurrences(of: "/", with: "_")
        let cached = Paths.artworkCache.appendingPathComponent(cacheName)
        let miss = cached.appendingPathExtension("miss")
        if let img = NSImage(contentsOf: cached) { return img }
        if FileManager.default.fileExists(atPath: miss.path) { return nil }
        guard remoteEnabled, let url = remoteURL(game) else { return nil }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let img = NSImage(data: data) else {
                FileManager.default.createFile(atPath: miss.path, contents: nil)
                return nil
            }
            try? data.write(to: cached)
            return img
        } catch {
            return nil // offline: try again next launch
        }
    }

    /// libretro-thumbnails on GitHub: one repo per system ("Sony - PlayStation" ->
    /// "Sony_-_PlayStation"); filenames swap these characters for underscores.
    /// (thumbnails.libretro.com used to mirror this but now serves an empty index.)
    static func remoteURL(_ game: Game) -> URL? {
        let name = game.baseName.map { "&*/:`<>?\\|".contains($0) ? "_" : String($0) }.joined()
        let repo = game.system.thumbnailDB.replacingOccurrences(of: " ", with: "_")
        let path = "/libretro-thumbnails/\(repo)/master/Named_Boxarts/\(name).png"
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "&+"))) else { return nil }
        return URL(string: "https://raw.githubusercontent.com\(encoded)")
    }
}
