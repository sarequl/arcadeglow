import Foundation

/// A free homebrew game ArcadeGlow can install in one click. Every entry is
/// downloaded from its author's own release page and checked against a pinned
/// SHA-256, so a changed or tampered file is rejected rather than run.
///
/// Rules for adding a game: it must be original (no characters or trademarks
/// from commercial franchises), the author must publish the ROM themselves, and
/// the license must allow free distribution.
struct CatalogGame: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let systemID: String
    let author: String
    let genre: String
    let blurb: String
    let license: String
    let homepage: URL
    let download: URL
    let fileName: String
    let sha256: String
    let size: Int
    /// Screenshot or title screen from the project's repository.
    let art: URL?
    /// Unit-space crop applied to `art` (x, y, width, height), for images that
    /// contain more than the game screen.
    let artCrop: CGRect?

    var system: GameSystem { GameSystem.byID[systemID]! }
    var installedURL: URL { Paths.games.appendingPathComponent(systemID, isDirectory: true).appendingPathComponent(fileName) }
    var sizeLabel: String { ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) }
}

enum Catalog {
    private static func gh(_ repo: String) -> URL { URL(string: "https://github.com/\(repo)")! }
    private static func raw(_ path: String) -> URL { URL(string: "https://raw.githubusercontent.com/\(path)")! }

    static let games: [CatalogGame] = [
        CatalogGame(
            id: "cave-story-md", title: "Cave Story", systemID: "genesis",
            author: "Pixel · Mega Drive port by andwn", genre: "Action adventure",
            blurb: "The indie classic, rebuilt for the Mega Drive. Wake up in a cave with no memory, find a gun, and fight your way through a floating island full of secrets.",
            license: "Freeware",
            homepage: gh("andwn/cave-story-md"),
            download: URL(string: "https://github.com/andwn/cave-story-md/releases/download/v0.8.8/doukutsu-en.gen")!,
            fileName: "Cave Story (MD port).gen",
            sha256: "053ed9009b47512972d7fd0954f3c251774422be8be6eb8df90f39fe22b50061", size: 4_194_304,
            art: raw("andwn/cave-story-md/master/doc/screen01.png"),
            artCrop: CGRect(x: 0.5, y: 0.085, width: 0.5, height: 0.915)),
        CatalogGame(
            id: "nova", title: "Nova the Squirrel", systemID: "nes",
            author: "NovaSquirrel", genre: "Platformer",
            blurb: "A full-length NES platformer with a squirrel who can copy enemy abilities. Big levels, lots of moves, made by one person over years.",
            license: "GPL-3.0",
            homepage: gh("NovaSquirrel/NovaTheSquirrel"),
            download: URL(string: "https://github.com/NovaSquirrel/NovaTheSquirrel/releases/download/v1.0.6a/nova.nes")!,
            fileName: "Nova the Squirrel.nes",
            sha256: "e4780e90b9d1587489bfb797d2ca395be21371ea9262fa9f87f99324ec6960ab", size: 262_160,
            art: raw("NovaSquirrel/NovaTheSquirrel/master/tools/title/title.png"), artCrop: nil),
        CatalogGame(
            id: "ucity", title: "µCity", systemID: "gbc",
            author: "AntonioND", genre: "City builder",
            blurb: "A real city-building sim on the Game Boy Color. Zone land, lay roads and power lines, balance the budget, and survive disasters.",
            license: "GPL-3.0",
            homepage: gh("AntonioND/ucity"),
            download: URL(string: "https://github.com/AntonioND/ucity/releases/download/v1.3/ucity.gbc")!,
            fileName: "uCity.gbc",
            sha256: "9422ee2ca7b7ea1d46b58b2a429fff3f354dfd3e732dee1e7ae6220f148ce6e0", size: 131_072,
            art: raw("AntonioND/ucity/master/screenshot.png"), artCrop: nil),
        CatalogGame(
            id: "starfall-salvage", title: "Starfall Salvage", systemID: "gbc",
            author: "steph4n-gh", genre: "Space adventure",
            blurb: "Fly a momentum-heavy salvage ship through 18 story missions and 72 rooms, rescue crew, and take on guardians. Arcade sorties when you just want to fly.",
            license: "MIT",
            homepage: gh("steph4n-gh/starfall-salvage"),
            download: URL(string: "https://github.com/steph4n-gh/starfall-salvage/releases/download/v1.2/Starfall-Salvage-1.2.gbc")!,
            fileName: "Starfall Salvage.gbc",
            sha256: "da88897984d4ead183a8e14aa9c7dcea91592445e27a9cd62517cba432f83a78", size: 1_048_576,
            art: raw("steph4n-gh/starfall-salvage/main/assets/interface/title-v1.2/title-color.png"), artCrop: nil),
        CatalogGame(
            id: "libbet", title: "Libbet and the Magic Floor", systemID: "gb",
            author: "Damian Yerrick", genre: "Puzzle",
            blurb: "Roll across every tile of each floor without getting stuck. A tidy, clever puzzle game for the original Game Boy.",
            license: "zlib",
            homepage: gh("pinobatch/libbet"),
            download: URL(string: "https://github.com/pinobatch/libbet/releases/download/v0.08/libbet.gb")!,
            fileName: "Libbet and the Magic Floor.gb",
            sha256: "3607412031c8287cf878299ce96e581e85b852dde703806343b95576fa3ff1a9", size: 32_768,
            art: nil, artCrop: nil),
        CatalogGame(
            id: "thwaite", title: "Thwaite", systemID: "nes",
            author: "Damian Yerrick", genre: "Missile defense",
            blurb: "Defend a small town from incoming missiles. Fast, tense arcade action with a two-player mode.",
            license: "GPL-3.0",
            homepage: gh("pinobatch/thwaite-nes"),
            download: URL(string: "https://github.com/pinobatch/thwaite-nes/releases/download/v0.04/thwaite.nes")!,
            fileName: "Thwaite.nes",
            sha256: "a2df24d9c9f72e56c2fdc4c703becc47a5700ad0158da8208247635ebeb3779c", size: 24_592,
            art: raw("pinobatch/thwaite-nes/master/docs/manual_title.png"), artCrop: nil),
        CatalogGame(
            id: "croom", title: "Concentration Room", systemID: "nes",
            author: "Damian Yerrick", genre: "Card matching",
            blurb: "Flip cards, find pairs, beat the clock. A polished memory game with solo and two-player modes.",
            license: "GPL-3.0",
            homepage: gh("pinobatch/croom-nes"),
            download: URL(string: "https://github.com/pinobatch/croom-nes/releases/download/v0.02a/croom.nes")!,
            fileName: "Concentration Room.nes",
            sha256: "2ce17df1ad66a8a0533c0a8739f5b5ebe275c264924bbe350c42c5ac0394f20e", size: 24_592,
            art: raw("pinobatch/croom-nes/master/docs/croom_screenshot01.png"), artCrop: nil),
        CatalogGame(
            id: "roborun", title: "RoboRun", systemID: "nes",
            author: "heaven-hm", genre: "Platformer",
            blurb: "Guide a little robot through levels of coins, stars and hazards. A compact platformer written in C.",
            license: "GPL-3.0",
            homepage: gh("heaven-hm/roborun-nes"),
            download: URL(string: "https://github.com/heaven-hm/roborun-nes/releases/download/1.1/RoboRun-NES_1.1.nes")!,
            fileName: "RoboRun.nes",
            sha256: "16a3c5d52d8f4d71322e2e24530c66292c015f5969d38ace826a9231eb5ea516", size: 40_976,
            art: raw("heaven-hm/roborun-nes/main/res/game_title.png"),
            artCrop: CGRect(x: 0.25, y: 0, width: 0.5, height: 1)),
        CatalogGame(
            id: "runner", title: "Runner", systemID: "nes",
            author: "zorchenhimer", genre: "Endless runner",
            blurb: "Jump, keep running, beat your best distance. A quick pick-up-and-play infinite runner.",
            license: "MIT",
            homepage: gh("zorchenhimer/nes-runner"),
            download: URL(string: "https://github.com/zorchenhimer/nes-runner/releases/download/v1/runner.nes")!,
            fileName: "Runner.nes",
            sha256: "1a67bfabdde2d96eacb04eb7f9d17e8da6c082d4976c318315fe31e2d19b4384", size: 81_936,
            art: nil, artCrop: nil),
    ]

    static let featured = games[0]

    private static let byFileName: [String: CatalogGame] = Dictionary(uniqueKeysWithValues: games.map { ($0.fileName, $0) })

    /// The catalog entry for an installed game, if it came from the catalog.
    static func entry(for url: URL) -> CatalogGame? {
        guard url.path.hasPrefix(Paths.games.path) else { return nil }
        return byFileName[url.lastPathComponent]
    }
}
