import SwiftUI

struct ArtworkView: View {
    let game: Game
    @State private var image: NSImage?
    @State private var loaded = false

    var body: some View {
        ZStack {
            GeneratedArt(game: game)
            if let image {
                ZStack {
                    Image(nsImage: image).resizable().scaledToFill().blur(radius: 24).opacity(0.55)
                    Image(nsImage: image).resizable().interpolation(.medium).scaledToFit()
                        .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
                        .padding(6)
                }
                .background(Theme.ink)
                .transition(.opacity)
            }
        }
        .task(id: game.id) {
            let img = await ArtworkStore.shared.image(for: game)
            withAnimation(.easeOut(duration: 0.25)) { image = img }
        }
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
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(hover ? sys.color.opacity(0.9) : Theme.stroke, lineWidth: hover ? 1.5 : 1))
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 50, height: 50)
                            .background(Circle().fill(sys.color).shadow(color: sys.color, radius: 16))
                            .opacity(hover ? 1 : 0)
                            .scaleEffect(hover ? 1 : 0.7)
                    }
                if model.library.isFavorite(game) {
                    Image(systemName: "heart.fill").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.rose)
                        .padding(7).background(Circle().fill(.black.opacity(0.6)))
                        .padding(8)
                }
            }
            .shadow(color: hover ? sys.color.opacity(0.45) : .black.opacity(0.35), radius: hover ? 22 : 8, y: hover ? 10 : 4)

            VStack(alignment: .leading, spacing: 3) {
                Text(game.title).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
                Text(sys.shortName).font(Theme.mono(10, .bold)).tracking(1).foregroundStyle(sys.color)
            }
            .padding(.horizontal, 2)
        }
        .scaleEffect(hover ? 1.035 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: hover)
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
        .shadow(color: hover ? sys.color.opacity(0.35) : .clear, radius: 20, y: 8)
        .scaleEffect(hover ? 1.02 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hover)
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
