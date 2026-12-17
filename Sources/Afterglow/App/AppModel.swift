import SwiftUI
import Observation

enum SidebarItem: Hashable {
    case store, home, favorites, system(String), cores
}

@MainActor @Observable
final class AppModel {
    let library = Library()
    let cores = CoreManager()
    let store: GameStore
    var selection: SidebarItem = .home
    var search = ""
    private(set) var session: EmulatorSession?
    /// A game waiting on a core download the user hasn't confirmed yet.
    var pendingCoreGame: Game?
    var controllers: [String] = []

    init() {
        store = GameStore(library: library, cores: cores)
        InputHub.shared.onControllersChanged = { [weak self] names in
            Task { @MainActor in self?.controllers = names }
        }
        Task { await library.rescan() }
    }

    func coreName(for game: Game) -> String? { cores.bestCore(for: game.system) }

    func play(_ game: Game) {
        guard session == nil else { return }
        guard let name = coreName(for: game), let path = cores.path(for: name) else {
            pendingCoreGame = game
            return
        }
        let s = EmulatorSession(game: game, coreName: name)
        session = s
        s.start(corePath: path)
    }

    /// Store "Get": install only. Launching straight into a game after a download
    /// yanks people out of browsing, so we confirm and let them press Play.
    func install(_ entry: CatalogGame) async {
        await store.install(entry)
        if store.isReady(entry) { announce("\(entry.title) is ready. Press Play, or find it in All Games.") }
    }

    func play(_ entry: CatalogGame) {
        guard let game = store.libraryGame(for: entry) else { return }
        play(game)
    }

    /// Short-lived confirmation shown at the bottom of the library window.
    private(set) var notice: String?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    func announce(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    func downloadCoreAndPlay(_ game: Game) async {
        pendingCoreGame = nil
        let core = game.system.defaultCore
        await cores.install(core)
        if case .installed = cores.status(of: core) { play(game) }
    }

    func quitGame() {
        guard let s = session else { return }
        s.stop()
        library.markPlayed(s.game, seconds: s.playedSeconds)
        session = nil
        if let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add to Library"
        panel.message = "Pick a folder with your ROM files. Subfolders are included."
        if panel.runModal() == .OK { panel.urls.forEach { library.add(folder: $0) } }
    }

    var visibleGames: [Game] {
        let base: [Game]
        switch selection {
        case .home, .cores, .store: base = library.games
        case .favorites: base = library.favorites
        case .system(let id): base = library.games.filter { $0.systemID == id }
        }
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.system.shortName.localizedCaseInsensitiveContains(q) }
    }
}
