import SwiftUI

struct CoresView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GlowScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("LIBRETRO · NIGHTLY · \(CoreManager.arch.uppercased())").font(Theme.mono(10.5, .semibold)).tracking(1.4).foregroundStyle(Theme.cyan)
                    Text("Cores & BIOS").font(Theme.display(34))
                    Text("Cores are the emulators that run your games, built natively for your Mac. They download on first play, or grab them all here. Cores already installed for RetroArch are picked up automatically.")
                        .font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.dim).frame(maxWidth: 620, alignment: .leading)
                }

                if model.library.games.isEmpty {
                    HStack(spacing: 14) {
                        Image(systemName: "info.circle.fill").font(.system(size: 22)).foregroundStyle(Theme.ember)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Cores are the emulators, not the games").font(.system(size: 14, weight: .semibold, design: .rounded))
                            Text("Your library is empty. Grab a free game and its core installs automatically, or add a folder of ROM files you own.")
                                .font(.system(size: 12.5, design: .rounded)).foregroundStyle(Theme.dim)
                        }
                        Spacer(minLength: 8)
                        Button { model.selection = .store } label: { Label("Get Free Games", systemImage: "gift.fill") }
                            .buttonStyle(GlowButtonStyle(tint: Theme.ember))
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.ember.opacity(0.1)))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.ember.opacity(0.4)))
                }

                HStack(spacing: 10) {
                    Button { Task { for s in GameSystem.all { await model.cores.install(s.defaultCore) } } } label: {
                        Label("Download All", systemImage: "arrow.down.circle.fill")
                    }.buttonStyle(GlowButtonStyle(tint: Theme.violet))
                    Button { NSWorkspace.shared.open(Paths.system) } label: { Label("Open BIOS Folder", systemImage: "folder") }
                        .buttonStyle(GlowButtonStyle(prominent: false))
                    Button { NSWorkspace.shared.open(Paths.cores) } label: { Label("Open Cores Folder", systemImage: "shippingbox") }
                        .buttonStyle(GlowButtonStyle(prominent: false))
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                    ForEach(GameSystem.all) { CoreTile(system: $0) }
                }

                Text("N64 and PSP render with OpenGL and need a reasonably modern Mac. PSP also fetches PPSSPP's font and UI files (about 10 MB) into the BIOS folder. PlayStation runs best with a BIOS (e.g. scph5501.bin) in that folder too.")
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.faint).frame(maxWidth: 620, alignment: .leading)
            }
            .padding(.horizontal, 34).padding(.vertical, 40)
        }
    }
}

struct CoreTile: View {
    @Environment(AppModel.self) private var model
    let system: GameSystem

    var body: some View {
        let core = system.defaultCore
        let status = model.cores.status(of: core)
        HStack(spacing: 14) {
            Text(system.shortName).font(Theme.mono(12, .black)).foregroundStyle(system.color)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 12).fill(system.color.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(system.color.opacity(0.35)))
                .shadow(color: isInstalled(status) ? system.color.opacity(0.5) : .clear, radius: 10)
            VStack(alignment: .leading, spacing: 4) {
                Text(system.name).font(.system(size: 13.5, weight: .semibold, design: .rounded)).lineLimit(1)
                Text(core).font(Theme.mono(10.5)).foregroundStyle(Theme.dim)
                if case .downloading(let p) = status {
                    ProgressView(value: p).tint(system.color).controlSize(.small)
                } else if case .failed(let msg) = status {
                    Text(msg).font(Theme.mono(9.5)).foregroundStyle(Theme.ember).lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            switch status {
            case .installed:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    .help("Installed. Right-click to reinstall or remove.")
                    .contextMenu {
                        Button("Reinstall") { Task { await model.cores.install(core) } }
                        Button("Remove", role: .destructive) { model.cores.uninstall(core) }
                    }
            case .downloading:
                ProgressView().controlSize(.small)
            default:
                Button { Task { await model.cores.install(core) } } label: { Image(systemName: "arrow.down") }
                    .buttonStyle(GlowButtonStyle(tint: system.color))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.panel.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.stroke))
    }

    private func isInstalled(_ s: CoreManager.Status) -> Bool { if case .installed = s { return true }; return false }
}

struct CoreDownloadSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let game: Game

    var body: some View {
        let sys = game.system
        VStack(spacing: 18) {
            Text(sys.shortName).font(Theme.mono(20, .black)).foregroundStyle(sys.color)
                .frame(width: 70, height: 70)
                .background(RoundedRectangle(cornerRadius: 16).fill(sys.color.opacity(0.14)))
                .shadow(color: sys.color.opacity(0.6), radius: 18)
            VStack(spacing: 6) {
                Text("Get the \(sys.shortName) core?").font(Theme.display(22))
                Text("\(game.title) runs on **\(sys.defaultCore)**. ArcadeGlow will download it once from libretro's official buildbot (a few MB) and keep it for every \(sys.shortName) game.")
                    .multilineTextAlignment(.center).font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.dim)
                Text(CoreManager.downloadURL(for: sys.defaultCore).host() ?? "").font(Theme.mono(10)).foregroundStyle(Theme.faint)
            }
            HStack {
                Button("Not Now") { model.pendingCoreGame = nil; dismiss() }.buttonStyle(GlowButtonStyle(prominent: false))
                    .keyboardShortcut(.cancelAction)
                Button("Download & Play") {
                    let g = game
                    dismiss()
                    Task { await model.downloadCoreAndPlay(g) }
                }
                .buttonStyle(GlowButtonStyle(tint: sys.color))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(30)
        .frame(width: 420)
        .background(Theme.panel)
    }
}
