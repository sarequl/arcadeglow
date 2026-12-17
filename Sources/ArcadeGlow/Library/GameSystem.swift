import SwiftUI

/// A console ArcadeGlow knows how to run. The folder aliases match the
/// common `roms/<system>` folder layout, so organised collections sort themselves.
struct GameSystem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let shortName: String
    let maker: String
    let year: Int
    let extensions: [String]
    let folderAliases: [String]
    /// Preferred libretro core first. All must be software-rendered.
    let cores: [String]
    /// Database name used by thumbnails.libretro.com.
    let thumbnailDB: String
    let hue: Double
    let aspect: Double?

    var color: Color { Color(hue: hue, saturation: 0.78, brightness: 0.98) }
    var deepColor: Color { Color(hue: hue, saturation: 0.85, brightness: 0.42) }
    var defaultCore: String { cores[0] }

    static func == (a: GameSystem, b: GameSystem) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

extension GameSystem {
    static let all: [GameSystem] = [
        .init(id: "nes", name: "Nintendo Entertainment System", shortName: "NES", maker: "Nintendo", year: 1983,
              extensions: ["nes", "fds", "unf", "unif"], folderAliases: ["nes", "fc", "famicom", "fds"],
              cores: ["fceumm", "nestopia", "quicknes"], thumbnailDB: "Nintendo - Nintendo Entertainment System", hue: 0.99, aspect: 4.0 / 3.0),
        .init(id: "snes", name: "Super Nintendo", shortName: "SNES", maker: "Nintendo", year: 1990,
              extensions: ["sfc", "smc", "swc", "fig", "bs"], folderAliases: ["snes", "sfc", "superfamicom", "snes-hacks"],
              cores: ["snes9x", "bsnes"], thumbnailDB: "Nintendo - Super Nintendo Entertainment System", hue: 0.76, aspect: 4.0 / 3.0),
        .init(id: "gb", name: "Game Boy", shortName: "GB", maker: "Nintendo", year: 1989,
              extensions: ["gb"], folderAliases: ["gb", "gameboy"],
              cores: ["gambatte", "mgba", "sameboy"], thumbnailDB: "Nintendo - Game Boy", hue: 0.28, aspect: nil),
        .init(id: "gbc", name: "Game Boy Color", shortName: "GBC", maker: "Nintendo", year: 1998,
              extensions: ["gbc"], folderAliases: ["gbc", "gameboycolor"],
              cores: ["gambatte", "mgba", "sameboy"], thumbnailDB: "Nintendo - Game Boy Color", hue: 0.88, aspect: nil),
        .init(id: "gba", name: "Game Boy Advance", shortName: "GBA", maker: "Nintendo", year: 2001,
              extensions: ["gba"], folderAliases: ["gba", "gameboyadvance"],
              cores: ["mgba", "vba_next", "gpsp"], thumbnailDB: "Nintendo - Game Boy Advance", hue: 0.69, aspect: nil),
        .init(id: "n64", name: "Nintendo 64", shortName: "N64", maker: "Nintendo", year: 1996,
              extensions: ["z64", "n64", "v64"], folderAliases: ["n64", "nintendo64"],
              cores: ["mupen64plus_next", "parallel_n64"], thumbnailDB: "Nintendo - Nintendo 64", hue: 0.36, aspect: 4.0 / 3.0),
        .init(id: "genesis", name: "Mega Drive / Genesis", shortName: "MD", maker: "Sega", year: 1988,
              extensions: ["md", "gen", "smd", "bin"], folderAliases: ["genesis", "megadrive", "md"],
              cores: ["genesis_plus_gx", "picodrive"], thumbnailDB: "Sega - Mega Drive - Genesis", hue: 0.58, aspect: 4.0 / 3.0),
        .init(id: "sms", name: "Master System", shortName: "SMS", maker: "Sega", year: 1985,
              extensions: ["sms"], folderAliases: ["mastersystem", "sms"],
              cores: ["genesis_plus_gx", "picodrive"], thumbnailDB: "Sega - Master System - Mark III", hue: 0.03, aspect: 4.0 / 3.0),
        .init(id: "gamegear", name: "Game Gear", shortName: "GG", maker: "Sega", year: 1990,
              extensions: ["gg"], folderAliases: ["gamegear", "gg"],
              cores: ["genesis_plus_gx"], thumbnailDB: "Sega - Game Gear", hue: 0.62, aspect: nil),
        .init(id: "pce", name: "PC Engine / TurboGrafx-16", shortName: "PCE", maker: "NEC", year: 1987,
              extensions: ["pce", "sgx"], folderAliases: ["pcengine", "pce", "tg16", "turbografx"],
              cores: ["mednafen_pce_fast"], thumbnailDB: "NEC - PC Engine - TurboGrafx 16", hue: 0.08, aspect: 4.0 / 3.0),
        .init(id: "psx", name: "PlayStation", shortName: "PS1", maker: "Sony", year: 1994,
              extensions: ["cue", "chd", "pbp", "m3u"], folderAliases: ["psx", "ps1", "playstation"],
              cores: ["pcsx_rearmed"], thumbnailDB: "Sony - PlayStation", hue: 0.55, aspect: 4.0 / 3.0),
        .init(id: "psp", name: "PlayStation Portable", shortName: "PSP", maker: "Sony", year: 2004,
              extensions: ["iso", "cso"], folderAliases: ["psp"],
              cores: ["ppsspp"], thumbnailDB: "Sony - PlayStation Portable", hue: 0.52, aspect: nil),
        .init(id: "ngp", name: "Neo Geo Pocket", shortName: "NGP", maker: "SNK", year: 1998,
              extensions: ["ngp", "ngc"], folderAliases: ["ngp", "ngpc"],
              cores: ["mednafen_ngp"], thumbnailDB: "SNK - Neo Geo Pocket Color", hue: 0.14, aspect: nil),
        .init(id: "ws", name: "WonderSwan", shortName: "WS", maker: "Bandai", year: 1999,
              extensions: ["ws", "wsc"], folderAliases: ["wonderswan", "wonderswancolor", "ws", "wsc"],
              cores: ["mednafen_wswan"], thumbnailDB: "Bandai - WonderSwan Color", hue: 0.47, aspect: nil),
        .init(id: "atari2600", name: "Atari 2600", shortName: "2600", maker: "Atari", year: 1977,
              extensions: ["a26"], folderAliases: ["atari2600", "a2600"],
              cores: ["stella"], thumbnailDB: "Atari - 2600", hue: 0.05, aspect: 4.0 / 3.0),
        .init(id: "j2me", name: "Java Phones", shortName: "JAVA", maker: "Nokia, Sony Ericsson & co.", year: 2002,
              extensions: ["jar", "kjx"], folderAliases: ["j2me", "java", "javame", "mobile", "phone"],
              cores: ["freej2me_plus"], thumbnailDB: "", hue: 0.11, aspect: nil),
        .init(id: "arcade", name: "Arcade", shortName: "ARC", maker: "Various", year: 1980,
              extensions: ["zip"], folderAliases: ["arcade", "fbneo", "fba", "mame", "mame2003", "neogeo", "cps1", "cps2", "cps3"],
              cores: ["fbneo", "mame2003_plus"], thumbnailDB: "FBNeo - Arcade Games", hue: 0.93, aspect: 4.0 / 3.0),
    ]

    /// The built-in demo game. Not part of `all`, so it never matches ROM folders.
    static let demo = GameSystem(id: "demo", name: "ArcadeGlow Demo", shortName: "DEMO", maker: "ArcadeGlow", year: 2026,
                                 extensions: [], folderAliases: [], cores: ["arcadeglow_demo"], thumbnailDB: "",
                                 hue: 0.9, aspect: nil)

    static let byID: [String: GameSystem] = Dictionary(uniqueKeysWithValues: (all + [demo]).map { ($0.id, $0) })

    /// Resolve a system from the ROM's parent folder first (e.g. roms/snes/), then the extension.
    /// `zipContents` are the file names inside a .zip or .7z, when there is one.
    static func detect(url: URL, zipContents: [String] = []) -> GameSystem? {
        let ext = url.pathExtension.lowercased()
        let parents = url.deletingLastPathComponent().pathComponents.reversed().prefix(3).map(folderKey)
        for folder in parents {
            if let sys = all.first(where: { $0.folderAliases.contains { folderKey($0) == folder } }) {
                // Folder match wins, as long as the file looks like a game at all.
                if sys.extensions.contains(ext) || ext == "zip" || ext == "7z" { return sys }
            }
        }
        // ".bin" and ".zip" are too ambiguous without folder context. A zip holding a
        // console ROM ("Tetris (World).gb") belongs to that console; anything else
        // (a bag of chip dumps like "cdu_21a.6f") is an arcade set.
        if ext == "zip" || ext == "7z" {
            for name in zipContents {
                let inner = (name as NSString).pathExtension.lowercased()
                guard inner != "bin", inner != "zip" else { continue }
                if let sys = all.first(where: { $0.id != "arcade" && $0.extensions.contains(inner) }) { return sys }
            }
            return byID["arcade"]
        }
        if ext == "bin" { return byID["genesis"] }
        return all.first { $0.extensions.contains(ext) }
    }

    /// "GameBoy Color-Games", "snes_roms", "N64 ROMs" -> "gameboycolor", "snes", "n64",
    /// so the many ways people name ROM folders still sort into the right system.
    static func folderKey(_ name: String) -> String {
        var words = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let filler: Set<String> = ["games", "game", "roms", "rom", "collection", "set", "files"]
        while words.count > 1, let last = words.last, filler.contains(last) { words.removeLast() }
        return words.joined()
    }

    static let allExtensions: Set<String> = Set(all.flatMap(\.extensions))
}
