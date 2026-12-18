import SwiftUI

struct ArtworkView: View {
    let game: Game
    @State private var image: NSImage?
    @State private var loaded = false

    var body: some View {
        // The cover fills the card edge to edge (cropping wide screenshots a little)
        // rather than letterboxing over a blurred backdrop, which read as gray bands.
        // Sizing comes from Color.clear so a fill image can never grow the card.
        Color.clear
            .overlay { GeneratedArt(game: game) }
            .overlay {
                if let image {
                    Image(nsImage: image).resizable()
                        // Small images are pixel art: keep the pixels crisp.
                        .interpolation(image.size.width < 400 ? .none : .medium)
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: game.id) { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .artworkChanged)) { note in
                if note.object as? String == game.id { Task { await load() } }
            }
    }

    private func load() async {
        let img = await ArtworkStore.shared.image(for: game)
        withAnimation(.easeOut(duration: 0.25)) { image = img }
    }
}

/// Placeholder "cartridge label" art for games with no box art.
struct GeneratedArt: View {
    let game: Game
    var body: some View {
        GeometryReader { geo in content(width: geo.size.width) }
    }

    private func content(width: CGFloat) -> some View {
        let sys = game.system
        let big = min(44, width / CGFloat(max(sys.shortName.count, 3)) * 1.25)
        let compact = width < 120
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [sys.deepColor, Theme.ink], startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { g, size in
                var stripes = Path()
                var x: CGFloat = -size.height
                while x < size.width {
                    stripes.move(to: CGPoint(x: x, y: size.height))
                    stripes.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += 14
                }
                g.stroke(stripes, with: .color(.white.opacity(0.035)), lineWidth: 5)
            }
            Text(sys.shortName)
                .font(Theme.mono(big, .black))
                .lineLimit(1)
                .foregroundStyle(sys.color.opacity(0.9))
                .shadow(color: sys.color.opacity(0.8), radius: big / 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: compact ? 0 : -18)
            if !compact {
                VStack(alignment: .leading, spacing: 4) {
                    Rectangle().fill(sys.color).frame(width: 22, height: 3)
                    Text(game.title).font(Theme.display(14, .bold)).lineLimit(2).foregroundStyle(.white.opacity(0.92))
                }
                .padding(12)
            }
        }
    }
}

struct GameCard: View {
    @Environment(AppModel.self) private var model
    let game: Game
    @State private var hover = false

    var body: some View {
        let sys = game.system
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                ArtworkView(game: game)
                    .aspectRatio(0.78, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        // Dim the art a touch so the play button reads on bright covers.
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(.black.opacity(hover ? 0.28 : 0))
                    }
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(hover ? sys.color : Theme.stroke, lineWidth: hover ? 2 : 1))
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: 1)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(sys.color))
                            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                            .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                            .opacity(hover ? 1 : 0)
                            .scaleEffect(hover ? 1 : 0.85)
                    }
                if model.library.isFavorite(game) {
                    Image(systemName: "heart.fill").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.rose)
                        .padding(7).background(Circle().fill(.black.opacity(0.6)))
                        .padding(8)
                }
            }
            .shadow(color: hover ? sys.color.opacity(0.35) : .black.opacity(0.35), radius: hover ? 16 : 8, y: hover ? 8 : 4)

            VStack(alignment: .leading, spacing: 3) {
                Text(game.title).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
                Text(sys.shortName).font(Theme.mono(10, .bold)).tracking(1).foregroundStyle(sys.color)
            }
            .padding(.horizontal, 2)
        }
        // Lift instead of scale: scaling made the first column overlap the page margin.
        .offset(y: hover ? -4 : 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hover)
        .onHover { hover = $0 }
        .contentShape(Rectangle())
        .onTapGesture { model.play(game) }
        .contextMenu {
            Button("Play") { model.play(game) }
            Button(model.library.isFavorite(game) ? "Remove from Favorites" : "Add to Favorites") { model.library.toggleFavorite(game) }
            Divider()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([game.url]) }
        }
        .help(game.title)
    }
}

/// Wide card for the "Jump back in" row.
struct RecentCard: View {
    @Environment(AppModel.self) private var model
    let game: Game
    @State private var hover = false

    var body: some View {
        let sys = game.system
        HStack(spacing: 14) {
            ArtworkView(game: game)
                .frame(width: 84, height: 108)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Pill(text: sys.shortName, color: sys.color)
                Text(game.title).font(Theme.display(17, .bold)).lineLimit(2)
                if let m = model.library.meta[game.id] {
                    Text(playLine(m)).font(Theme.mono(10)).foregroundStyle(Theme.dim)
                }
                Spacer(minLength: 0)
                Label("Resume", systemImage: "play.fill").font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(hover ? .white : sys.color)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: 300, height: 132)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [sys.deepColor.opacity(hover ? 0.9 : 0.55), Theme.panel], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(hover ? sys.color.opacity(0.7) : Theme.stroke))
        .shadow(color: hover ? sys.color.opacity(0.3) : .black.opacity(0.25), radius: hover ? 14 : 6, y: hover ? 6 : 3)
        .offset(y: hover ? -3 : 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hover)
        .onHover { hover = $0 }
        .contentShape(Rectangle())
        .onTapGesture { model.play(game) }
    }

    private func playLine(_ m: GameMeta) -> String {
        let mins = Int(m.playSeconds / 60)
        let time = mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(max(mins, 1))m"
        let when = m.lastPlayed.map { $0.formatted(.relative(presentation: .named)) } ?? ""
        return "\(time) played · \(when)"
    }
}
