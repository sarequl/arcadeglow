import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ZStack {
            if let session = model.session {
                PlayerView(session: session)
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
            } else {
                LibraryView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: model.session == nil)
        .sheet(item: $model.pendingCoreGame) { game in CoreDownloadSheet(game: game) }
    }
}

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var dropping = false

    private var accent: Color {
        if case .system(let id) = model.selection, let s = GameSystem.byID[id] { return s.color }
        if model.selection == .store { return Theme.cyan }
        return Theme.rose
    }

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 232)
            Rectangle().fill(Theme.stroke).frame(width: 1)
            ZStack {
                AmbientBackground(accent: accent)
                    .animation(.easeInOut(duration: 0.6), value: model.selection)
                content
            }
        }
        .background(Theme.ink)
        .ignoresSafeArea()
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        var isDir: ObjCBool = false
                        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                        model.library.add(folder: isDir.boolValue ? url : url.deletingLastPathComponent())
                    }
                }
            }
            return true
        }
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Theme.raised))
                    .overlay(Capsule().strokeBorder(Color.green.opacity(0.45)))
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
                    .padding(.bottom, 22)
                    .padding(.leading, 232) // center over the content pane, not the sidebar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.notice)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.sunset, style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
                    .padding(14).allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.selection {
        case .cores:
            CoresView()
        case .store:
            StoreView()
        default:
            if model.library.games.isEmpty {
                EmptyLibraryView()
            } else {
                GamesPane()
            }
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Wordmark(size: 19)
                .padding(.top, 14).padding(.horizontal, 20).padding(.bottom, 26)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    section("Discover")
                    row(.store, icon: "gift.fill", label: "Free Games", count: nil, color: Theme.cyan)

                    section("Library").padding(.top, 14)
                    row(.home, icon: "square.grid.2x2.fill", label: "All Games", count: model.library.games.count, color: Theme.rose)
                    row(.favorites, icon: "heart.fill", label: "Favorites", count: model.library.favorites.count, color: Theme.ember)

                    if !model.library.systemsPresent.isEmpty {
                        section("Systems").padding(.top, 14)
                        ForEach(model.library.systemsPresent) { sys in
                            row(.system(sys.id), icon: nil, label: sys.name, count: model.library.count(for: sys), color: sys.color, short: sys.shortName)
                        }
                    }

                    section("Advanced").padding(.top, 14)
                    row(.cores, icon: "cpu.fill", label: "Cores & BIOS", count: nil, color: Theme.cyan)
                }
                .padding(.horizontal, 10)
            }
            .scrollIndicators(.never)

            Spacer(minLength: 0)
            footer
        }
        .background(Theme.panel.opacity(0.92))
    }

    private func section(_ title: String) -> some View {
        Text(title.uppercased()).font(Theme.mono(10, .bold)).tracking(1.6).foregroundStyle(Theme.faint)
            .padding(.horizontal, 10).padding(.bottom, 6)
    }

    private func row(_ item: SidebarItem, icon: String?, label: String, count: Int?, color: Color, short: String? = nil) -> some View {
        let selected = model.selection == item
        return Button {
            withAnimation(.spring(response: 0.3)) { model.selection = item }
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let icon {
                        Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                    } else {
                        Text(short ?? "").font(Theme.mono(8.5, .black)).minimumScaleFactor(0.6)
                    }
                }
                .foregroundStyle(selected ? .white : color)
                .frame(width: 26, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(selected ? 0.9 : 0.14)))
                .shadow(color: selected ? color.opacity(0.7) : .clear, radius: 8)

                Text(label).font(.system(size: 13, weight: selected ? .semibold : .regular, design: .rounded))
                    .lineLimit(1)
                    .foregroundStyle(selected ? .white : .white.opacity(0.75))
                Spacer(minLength: 4)
                if let count { Text("\(count)").font(Theme.mono(10)).foregroundStyle(Theme.faint) }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07))
                        .overlay(alignment: .leading) {
                            Capsule().fill(color).frame(width: 3, height: 16).offset(x: -10).shadow(color: color, radius: 6)
                        }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Utilities only. Getting games lives in the "Free Games" row above, so the
    /// footer stays quiet: what you're playing with, add a folder, settings.
    private var footer: some View {
        let pad = model.controllers.first
        return HStack(spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: pad == nil ? "keyboard" : "gamecontroller.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(pad == nil ? Theme.dim : Theme.cyan)
                    .shadow(color: pad == nil ? .clear : Theme.cyan.opacity(0.8), radius: 5)
                Text(pad ?? "Keyboard")
                    .font(Theme.mono(10.5, .medium)).foregroundStyle(Theme.dim).lineLimit(1)
                if model.controllers.count > 1 {
                    Text("+\(model.controllers.count - 1)").font(Theme.mono(9.5, .bold)).foregroundStyle(Theme.cyan)
                }
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Color.white.opacity(0.045)))
            .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 0.5))
            .help(pad == nil ? "Playing with the keyboard. Connect a controller any time." : "Controller connected")

            Spacer(minLength: 4)

            // Plain SwiftUI buttons on purpose: an AppKit-backed Menu here throws
            // "needsUpdateConstraints during layout" when the window swaps to a game.
            Button { model.chooseFolder() } label: { FooterIcon(systemName: "folder.badge.plus") }
                .buttonStyle(.plain)
                .help("Add a folder of your own games")
            SettingsLink { FooterIcon(systemName: "gearshape.fill") }
                .buttonStyle(.plain)
                .help("Settings")
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Rectangle().fill(Theme.stroke).frame(height: 1), alignment: .top)
    }
}

/// A 28pt square icon button for the sidebar footer, lit on hover.
private struct FooterIcon: View {
    let systemName: String
    @State private var hovering = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(hovering ? .white : Theme.dim)
            .frame(width: 30, height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.1 : 0.045)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 0.5))
            .contentShape(Rectangle())
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

// MARK: - Games

struct GamesPane: View {
    @Environment(AppModel.self) private var model
    @AppStorage("largeCards") private var largeCards = false
    private var cardWidth: (min: CGFloat, max: CGFloat) { largeCards ? (220, 270) : (150, 185) }

    var body: some View {
        let games = model.visibleGames
        GlowScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if model.selection == .home && model.search.isEmpty && !model.library.recent.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("Jump back in")
                        ScrollView(.horizontal) {
                            HStack(spacing: 14) {
                                ForEach(model.library.recent.prefix(8)) { RecentCard(game: $0) }
                            }
                            .padding(.vertical, 6)
                        }
                        .scrollIndicators(.never)
                        // Let hover glows spill out instead of being cut into a hard rectangle.
                        // The outer page ScrollView still clips at the pane edge.
                        .scrollClipDisabled()
                    }
                }
                if games.isEmpty {
                    emptyResults
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        if model.selection == .home && model.search.isEmpty { sectionTitle("Library") }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: cardWidth.min, maximum: cardWidth.max), spacing: 22, alignment: .top)],
                                  alignment: .leading, spacing: 26) {
                            ForEach(games) { GameCard(game: $0) }
                        }
                    }
                }
            }
            .padding(.horizontal, 34).padding(.top, 40).padding(.bottom, 40)
        }
        .scrollIndicators(.automatic)
    }

    private var titleInfo: (String, String?, Color) {
        switch model.selection {
        case .favorites: return ("Favorites", "the ones you keep coming back to", Theme.ember)
        case .system(let id):
            let s = GameSystem.byID[id]!
            let n = model.library.count(for: s)
            return (s.name, "\(s.maker.uppercased()) · \(s.year) · \(n) \(n == 1 ? "GAME" : "GAMES")", s.color)
        default:
            let n = model.library.games.count, k = model.library.systemsPresent.count
            return ("All Games", "\(n) \(n == 1 ? "GAME" : "GAMES") · \(k) \(k == 1 ? "SYSTEM" : "SYSTEMS")", Theme.rose)
        }
    }

    private var header: some View {
        @Bindable var model = model
        let (title, subtitle, color) = titleInfo
        return HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                if let subtitle { Text(subtitle).font(Theme.mono(10.5, .semibold)).tracking(1.4).foregroundStyle(color) }
                Text(title).font(Theme.display(34)).lineLimit(1).minimumScaleFactor(0.6)
                    .shadow(color: color.opacity(0.4), radius: 18)
            }
            Spacer()
            if model.library.isScanning { ProgressView().controlSize(.small) }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.faint)
                TextField("Search", text: $model.search).textFieldStyle(.plain).frame(width: 170)
                if !model.search.isEmpty {
                    Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Theme.faint)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(Color.white.opacity(0.06)))
            .overlay(Capsule().strokeBorder(Theme.stroke))
            CardSizeToggle(large: $largeCards, tint: color)
        }
    }

    private func sectionTitle(_ s: String) -> some View {
        Text(s.uppercased()).font(Theme.mono(11, .bold)).tracking(2).foregroundStyle(Theme.dim)
    }

    private var emptyResults: some View {
        VStack(spacing: 10) {
            Image(systemName: model.selection == .favorites ? "heart" : "sparkle.magnifyingglass").font(.system(size: 34)).foregroundStyle(Theme.faint)
            Text(model.selection == .favorites ? "Right-click a game to favorite it." : "Nothing matches that.")
                .font(.system(size: 14, design: .rounded)).foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: .infinity).padding(.top, 80)
    }
}

// MARK: - First run

struct EmptyLibraryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GlowScrollView {
            VStack(spacing: 26) {
                VStack(spacing: 10) {
                    Text("Pick a game, press play").font(Theme.display(38))
                    Text("These are free games made for classic consoles by indie developers.\nOne click downloads the game and everything it needs.")
                        .multilineTextAlignment(.center).font(.system(size: 14, design: .rounded)).foregroundStyle(Theme.dim)
                        .lineSpacing(3)
                }
                .padding(.top, 20)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 170, maximum: 260), spacing: 18, alignment: .top), count: 3),
                          spacing: 18) {
                    ForEach(Catalog.games.prefix(3)) { StoreCard(entry: $0) }
                }
                .frame(maxWidth: 820)

                HStack(spacing: 12) {
                    Button { withAnimation(.spring(response: 0.3)) { model.selection = .store } } label: {
                        Label("See All Free Games", systemImage: "gift.fill")
                    }
                    .buttonStyle(GlowButtonStyle(tint: Theme.cyan))
                    Button { model.play(.demo) } label: { Label("Try the Demo", systemImage: "sparkles") }
                        .buttonStyle(GlowButtonStyle(prominent: false))
                }

                Button { model.chooseFolder() } label: {
                    Text("Already have ROM files? **Add a folder**").font(.system(size: 12, design: .rounded))
                }
                .buttonStyle(.plain).foregroundStyle(Theme.faint)
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
    }
}

/// Small / large card size, as two labelled icon buttons. Replaces an unlabelled
/// slider that nobody could tell the purpose of.
struct CardSizeToggle: View {
    @Binding var large: Bool
    let tint: Color

    var body: some View {
        HStack(spacing: 2) {
            option(false, icon: "square.grid.3x3.fill", help: "Smaller cards")
            option(true, icon: "square.grid.2x2.fill", help: "Larger cards")
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Theme.stroke))
    }

    private func option(_ value: Bool, icon: String, help: String) -> some View {
        let selected = large == value
        return Button { withAnimation(.spring(response: 0.3)) { large = value } } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 26)
                .foregroundStyle(selected ? .white : Theme.dim)
                .background(Capsule().fill(selected ? tint.opacity(0.85) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
