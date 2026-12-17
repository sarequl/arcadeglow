import SwiftUI

struct StoreView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GlowScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("FREE · LEGAL · ONE CLICK").font(Theme.mono(10.5, .semibold)).tracking(1.4).foregroundStyle(Theme.cyan)
                    Text("Free Games").font(Theme.display(34)).shadow(color: Theme.cyan.opacity(0.35), radius: 18)
                    Text("New games for classic consoles, made by indie developers who share them for free. Click Get and you're playing a few seconds later.")
                        .font(.system(size: 13.5, design: .rounded)).foregroundStyle(Theme.dim).frame(maxWidth: 620, alignment: .leading)
                }

                FeaturedCard(entry: Catalog.featured)

                VStack(alignment: .leading, spacing: 14) {
                    Text("ALL FREE GAMES").font(Theme.mono(11, .bold)).tracking(2).foregroundStyle(Theme.dim)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 300), spacing: 20, alignment: .top)],
                              alignment: .leading, spacing: 24) {
                        ForEach(Catalog.games.filter { $0.id != Catalog.featured.id }) { StoreCard(entry: $0) }
                    }
                }

                Text("Every game downloads from its creator's own page and is checked before it's installed. Click a game's source link to see its license and support the author.")
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.faint).frame(maxWidth: 620, alignment: .leading)
            }
            .padding(.horizontal, 34).padding(.vertical, 40)
        }
    }
}

/// Screenshot or title screen for a catalog game, with generated art as fallback.
struct CatalogArt: View {
    let entry: CatalogGame
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            GeneratedArt(game: Game(url: entry.installedURL, systemID: entry.systemID, title: entry.title,
                                    fileSize: 0, localArt: nil, blurb: nil))
            if let image {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFill()
                    .transition(.opacity)
            }
        }
        .clipped()
        .task(id: entry.id) {
            let img = await ArtworkStore.shared.image(for: entry)
            withAnimation(.easeOut(duration: 0.25)) { image = img }
        }
    }
}

struct FeaturedCard: View {
    let entry: CatalogGame
    @State private var hover = false

    var body: some View {
        let sys = entry.system
        HStack(spacing: 0) {
            Color.clear
                .overlay { CatalogArt(entry: entry) }
                .clipped()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(LinearGradient(colors: [.clear, Theme.panel], startPoint: .center, endPoint: .trailing))
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Pill(text: "FEATURED", color: Theme.cyan)
                    Pill(text: sys.shortName, color: sys.color)
                }
                Text(entry.title).font(Theme.display(30))
                Text("\(entry.author) · \(entry.genre)").font(Theme.mono(10.5)).foregroundStyle(Theme.dim)
                Text(entry.blurb).font(.system(size: 13, design: .rounded)).foregroundStyle(.white.opacity(0.8))
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                HStack(spacing: 10) {
                    StoreButton(entry: entry, large: true)
                    SourceLink(entry: entry)
                }
            }
            .padding(24)
            .frame(width: 360, alignment: .leading)
            .background(Theme.panel)
        }
        .frame(height: 270)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(hover ? sys.color.opacity(0.7) : Theme.stroke))
        .shadow(color: hover ? sys.color.opacity(0.35) : .black.opacity(0.4), radius: hover ? 26 : 14, y: 8)
        .onHover { hover = $0 }
        .animation(.spring(response: 0.3), value: hover)
    }
}

struct StoreCard: View {
    let entry: CatalogGame
    @State private var hover = false

    var body: some View {
        let sys = entry.system
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay { CatalogArt(entry: entry) }
                .clipped()
                .overlay(alignment: .topLeading) { Pill(text: sys.shortName, color: sys.color).padding(10) }
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title).font(.system(size: 15, weight: .bold, design: .rounded)).lineLimit(1)
                Text("\(entry.author) · \(entry.genre)").font(Theme.mono(10)).foregroundStyle(Theme.dim).lineLimit(1)
                Text(entry.blurb).font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                    .lineLimit(3, reservesSpace: true)
                HStack {
                    StoreButton(entry: entry)
                    Spacer()
                    SourceLink(entry: entry)
                }
                .padding(.top, 4)
            }
            .padding(14)
        }
        .background(Theme.panel.opacity(0.9))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(hover ? sys.color.opacity(0.7) : Theme.stroke))
        .shadow(color: hover ? sys.color.opacity(0.3) : .black.opacity(0.3), radius: hover ? 16 : 8, y: hover ? 8 : 4)
        .offset(y: hover ? -4 : 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hover)
        .onHover { hover = $0 }
    }
}

struct SourceLink: View {
    let entry: CatalogGame
    var body: some View {
        // A Button, not a Link: SwiftUI's Link uses a styled-text responder whose hit
        // area changes on every layout pass, and with a full-size-content window that
        // drives AppKit's drag-region update into a loop that aborts the app.
        Button { NSWorkspace.shared.open(entry.homepage) } label: {
            HStack(spacing: 4) {
                Text(entry.license).font(Theme.mono(9.5, .semibold)).lineLimit(1)
                Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(Theme.faint)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Source and license on GitHub")
    }
}

/// Get → progress → Play, all in one control.
struct StoreButton: View {
    @Environment(AppModel.self) private var model
    let entry: CatalogGame
    var large = false

    var body: some View {
        let tint = entry.system.color
        switch model.store.state(of: entry) {
        case .available:
            Button { Task { await model.install(entry) } } label: {
                Label("Get", systemImage: "arrow.down.circle.fill").lineLimit(1).fixedSize()
            }
            .buttonStyle(GlowButtonStyle(tint: tint))
        case .working(let phase, let progress):
            HStack(spacing: 8) {
                if let progress {
                    ProgressView(value: progress).progressViewStyle(.circular).controlSize(.small).tint(tint)
                    Text("\(phase) \(Int(progress * 100))%").lineLimit(1).fixedSize()
                } else {
                    ProgressView().controlSize(.small)
                    Text("\(phase)…").lineLimit(1).fixedSize()
                }
            }
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(tint.opacity(0.15)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.4)))
        case .installed:
            Button { model.play(entry) } label: { Label("Play", systemImage: "play.fill") }
                .buttonStyle(GlowButtonStyle(tint: tint))
                .contextMenu {
                    Button("Remove Game", role: .destructive) { Task { await model.store.uninstall(entry) } }
                }
        case .failed(let message):
            Button { Task { await model.install(entry) } } label: { Label("Retry", systemImage: "exclamationmark.arrow.circlepath") }
                .buttonStyle(GlowButtonStyle(tint: Theme.ember))
                .help(message)
        }
    }
}
