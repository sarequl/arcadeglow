import Foundation

/// Arcade cores find a game by its zip name: "dino.zip" is Cadillacs & Dinosaurs,
/// "cadillacs-dinosaurs-930201-usa.zip" is nothing. Many download sites rename sets
/// like that. This identifies each zip by the checksums of the chips inside it,
/// against FBNeo's own database, and hands the core a correctly named link.
enum ArcadeSets {
    static let datURL = URL(string: "https://raw.githubusercontent.com/libretro/FBNeo/master/dats/FinalBurn%20Neo%20(ClrMame%20Pro%20XML,%20Arcade%20only).dat")!
    static var datFile: URL { Paths.support.appendingPathComponent("FBNeo Arcade.dat") }

    struct SetInfo { let name: String; let title: String; let parent: String?; let ownCRCs: Set<UInt32>; let allCRCs: Set<UInt32> }

    /// Returns the zip to hand the core: the original when its name is already a set
    /// name, otherwise a link with the right name in a staging folder that also holds
    /// correctly named links to the other sets beside it (clones need their parent).
    static func stage(_ zip: URL) throws -> URL {
        let db = try database()
        let folder = zip.deletingLastPathComponent()
        let ownName = zip.deletingPathExtension().lastPathComponent.lowercased()
        if db.sets[ownName] != nil { return zip }

        guard let target = identify(zip, db) else {
            throw CoreError.noRom("FBNeo doesn't recognise this arcade zip. Its files don't match any set in FBNeo's database, so it may be for a different emulator (MAME) or incomplete.")
        }

        // Name every zip in the folder, so a clone can find its parent and Neo Geo games their BIOS.
        var available: [String: URL] = [:]
        let siblings = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in siblings where file.pathExtension.lowercased() == "zip" {
            let base = file.deletingPathExtension().lastPathComponent.lowercased()
            if db.sets[base] != nil { available[base] = file } else if let s = identify(file, db) { available[s.name] = available[s.name] ?? file }
        }
        available[target.name] = zip

        // Parent and BIOS chain, e.g. kof97h -> kof97 -> neogeo.
        var missing: [String] = []
        var next = target.parent
        while let p = next, let info = db.sets[p] {
            let inSystem = [Paths.system.appendingPathComponent("\(p).zip"), Paths.system.appendingPathComponent("fbneo/\(p).zip")]
                .contains { FileManager.default.fileExists(atPath: $0.path) }
            if available[p] == nil && !inSystem { missing.append("\(p).zip (\(info.title))") }
            next = info.parent
        }
        if !missing.isEmpty {
            throw CoreError.noRom("\(target.title) is a clone, so it also needs \(missing.joined(separator: " and ")) in the same folder or in the System folder.")
        }

        let stageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("arcadeglow-sets/\(UUID().uuidString)", isDirectory: true).ensured()
        for (name, file) in available {
            try? FileManager.default.createSymbolicLink(at: stageDir.appendingPathComponent("\(name).zip"), withDestinationURL: file)
        }
        return stageDir.appendingPathComponent("\(target.name).zip")
    }

    /// The set whose chips best explain the zip's contents.
    static func identify(_ zip: URL, _ db: Database) -> SetInfo? {
        let crcs = Set(ZipPeek.entries(in: zip).map(\.crc)).subtracting([0])
        guard !crcs.isEmpty else { return nil }
        var votes: [String: Int] = [:]
        for crc in crcs { for name in db.byCRC[crc] ?? [] { votes[name, default: 0] += 1 } }
        let ranked = votes.compactMap { name, n -> (SetInfo, Int, Int)? in
            guard let s = db.sets[name] else { return nil }
            // Most chips matched, then the set whose own (non-shared) chips best fit the zip:
            // a parent zip holds everything, a clone zip only what differs.
            return (s, n, abs(s.ownCRCs.count - crcs.count))
        }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
        guard let best = ranked.first, best.1 * 2 >= crcs.count else { return nil }
        return best.0
    }

    // MARK: Database

    struct Database { let sets: [String: SetInfo]; let byCRC: [UInt32: [String]] }
    nonisolated(unsafe) private static var cached: Database?
    private static let lock = NSLock()

    static func database() throws -> Database {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        if !FileManager.default.fileExists(atPath: datFile.path) {
            guard let data = try? Data(contentsOf: datURL), data.count > 1_000_000 else {
                throw CoreError.noRom("This arcade zip has a non-standard name, and FBNeo's game list couldn't be downloaded to identify it. Check your connection and try again.")
            }
            try data.write(to: datFile, options: .atomic)
        }
        let parser = DatParser()
        guard let xml = XMLParser(contentsOf: datFile) else { throw CoreError.noRom("FBNeo's game list is unreadable.") }
        xml.delegate = parser
        xml.parse()
        var byCRC: [UInt32: [String]] = [:]
        for s in parser.sets.values { for c in s.allCRCs { byCRC[c, default: []].append(s.name) } }
        let db = Database(sets: parser.sets, byCRC: byCRC)
        cached = db
        return db
    }

    private final class DatParser: NSObject, XMLParserDelegate {
        var sets: [String: SetInfo] = [:]
        private var name = "", parent: String?, title = "", inDescription = false
        private var own = Set<UInt32>(), all = Set<UInt32>()

        func parser(_ p: XMLParser, didStartElement el: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            switch el {
            case "game", "machine":
                name = a["name"] ?? ""; parent = a["romof"] ?? a["cloneof"]; title = ""; own = []; all = []
            case "description": inDescription = true
            case "rom":
                guard let hex = a["crc"], let crc = UInt32(hex, radix: 16) else { return }
                all.insert(crc)
                if a["merge"] == nil { own.insert(crc) }
            default: break
            }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { if inDescription { title += s } }
        func parser(_ p: XMLParser, didEndElement el: String, namespaceURI: String?, qualifiedName: String?) {
            if el == "description" { inDescription = false }
            if el == "game" || el == "machine", !name.isEmpty {
                sets[name] = SetInfo(name: name, title: title, parent: parent, ownCRCs: own, allCRCs: all)
            }
        }
    }
}
