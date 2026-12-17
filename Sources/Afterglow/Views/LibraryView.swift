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
        default:
            if model.library.folders.isEmpty {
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
                .padding(.top, 44).padding(.horizontal, 20).padding(.bottom, 26)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    section("Library")
                    row(.home, icon: "square.grid.2x2.fill", label: "All Games", count: model.library.games.count, color: Theme.rose)
                    row(.favorites, icon: "heart.fill", label: "Favorites", count: model.library.favorites.count, color: Theme.ember)

                    if !model.library.systemsPresent.isEmpty {
                        section("Systems").padding(.top, 14)
                        ForEach(model.library.systemsPresent) { sys in
                            row(.system(sys.id), icon: nil, label: sys.name, count: model.library.count(for: sys), color: sys.color, short: sys.shortName)
                        }
                    }

                    section("Engine").padding(.top, 14)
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

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "gamecontroller.fill")
                    .foregroundStyle(model.controllers.isEmpty ? Theme.faint : Theme.cyan)
                    .shadow(color: model.controllers.isEmpty ? .clear : Theme.cyan, radius: 6)
                Text(model.controllers.first ?? "Keyboard")
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.dim).lineLimit(1)
                if model.controllers.count > 1 { Pill(text: "+\(model.controllers.count - 1)", color: Theme.cyan) }
            }
            HStack {
                Button { model.chooseFolder() } label: { Label("Add Folder", systemImage: "plus") }
                    .buttonStyle(GlowButtonStyle(prominent: false))
                Spacer()
                SettingsLink { Image(systemName: "gearshape.fill").foregroundStyle(Theme.dim) }
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(Rectangle().fill(Theme.stroke).frame(height: 1), alignment: .top)
    }
}

// MARK: - Games

struct GamesPane: View {
    @Environment(AppModel.self) private var model
    @AppStorage("cardSize") private var cardSize: Double = 168

    var body: some View {
        let games = model.visibleGames
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if model.selection == .home && model.search.isEmpty && !model.library.recent.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("Jump back in")
                        ScrollView(.horizontal) {
                            HStack(spacing: 14) {
                                ForEach(model.library.recent.prefix(8)) { RecentCard(game: $0) }
                            }
                            .padding(.vertical, 14).padding(.horizontal, 4)
                        }
                        .scrollIndicators(.never)
                        .padding(.vertical, -14).padding(.horizontal, -4)
                    }
                }
                if games.isEmpty {
                    emptyResults
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        if model.selection == .home && model.search.isEmpty { sectionTitle("Library") }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: cardSize, maximum: cardSize * 1.25), spacing: 22, alignment: .top)],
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
            return (s.name, "\(s.maker.uppercased()) · \(s.year) · \(model.library.count(for: s)) GAMES", s.color)
        default:
            let n = model.library.games.count
            return ("All Games", "\(n) GAMES · \(model.library.systemsPresent.count) SYSTEMS", Theme.rose)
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
            Slider(value: $cardSize, in: 130...240).frame(width: 90).controlSize(.mini).tint(color)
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
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 26) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.raised, Theme.panel], startPoint: .top, endPoint: .bottom))
                    .frame(width: 150, height: 176)
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.sunset, lineWidth: 1.5))
                    .shadow(color: Theme.rose.opacity(pulse ? 0.6 : 0.25), radius: pulse ? 40 : 18)
                VStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.ink).frame(width: 104, height: 62)
                        .overlay(Text("NO SIGNAL").font(Theme.mono(9, .bold)).tracking(2).foregroundStyle(Theme.rose.opacity(pulse ? 1 : 0.4)))
                    HStack(spacing: 34) {
                        Image(systemName: "dpad.fill").font(.system(size: 26))
                        VStack(spacing: 4) { Circle().frame(width: 11); HStack(spacing: 4) { Circle().frame(width: 11); Circle().frame(width: 11) } }
                    }
                    .foregroundStyle(.white.opacity(0.25))
                }
            }
            .onAppear { withAnimation(.easeInOut(duration: 1.6).repeatForever()) { pulse = true } }

            VStack(spacing: 10) {
                Text("Insert cartridge").font(Theme.display(38))
                Text("Add a folder of ROMs, or plug in your R36S SD card and pick its **roms** folder.\nAfterglow reads the `roms/<system>` layout and any gamelist.xml art automatically.")
                    .multilineTextAlignment(.center).font(.system(size: 14, design: .rounded)).foregroundStyle(Theme.dim)
                    .lineSpacing(3)
            }
            HStack(spacing: 12) {
                Button { model.chooseFolder() } label: { Label("Choose Folder", systemImage: "folder.fill") }
                    .buttonStyle(GlowButtonStyle())
                Button { model.play(.demo) } label: { Label("Try the Demo", systemImage: "sparkles") }
                    .buttonStyle(GlowButtonStyle(prominent: false))
            }
            Text("or drop a folder anywhere in this window").font(Theme.mono(10.5)).foregroundStyle(Theme.faint)

            HStack(spacing: 6) {
                ForEach(GameSystem.all) { s in
                    Text(s.shortName).font(Theme.mono(9, .bold)).foregroundStyle(s.color.opacity(0.8))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().strokeBorder(s.color.opacity(0.3)))
                }
            }
            .padding(.top, 10)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
