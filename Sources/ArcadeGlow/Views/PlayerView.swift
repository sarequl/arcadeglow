import SwiftUI

struct PlayerView: View {
    @Environment(AppModel.self) private var model
    @Bindable var session: EmulatorSession
    @AppStorage("showFPS") private var showFPS = false
    @State private var keys = KeyCapture()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch session.phase {
            case .loading:
                BootView(game: session.game)
            case .failed(let message):
                FailureView(game: session.game, message: message) { model.quitGame() }
            case .running:
                GameScreen(frameBuffer: session.frameBuffer, filter: session.filter,
                           aspect: session.game.system.aspect ?? session.aspect, integerScale: session.integerScale)
                    .ignoresSafeArea()
                    .onTapGesture(count: 2) { NSApp.keyWindow?.toggleFullScreen(nil) }
                    .blur(radius: session.isPaused ? 18 : 0)
                    .saturation(session.isPaused ? 0.6 : 1)
                    .animation(.easeOut(duration: 0.2), value: session.isPaused)
            }

            hud

            if session.isPaused, session.phase == .running {
                PauseMenu(session: session, keys: keys)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: session.isPaused)
        .onAppear { keys.attach(session: session, model: model) }
        .onDisappear { keys.detach() }
    }

    private var hud: some View {
        VStack {
            HStack {
                if session.isFastForwarding {
                    Label("4×", systemImage: "forward.fill").font(Theme.mono(12, .bold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(.black.opacity(0.6)))
                        .foregroundStyle(Theme.cyan)
                }
                Spacer()
                if showFPS, session.phase == .running {
                    Text(String(format: "%.0f FPS", session.fps)).font(Theme.mono(11, .bold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(.black.opacity(0.6)))
                        .foregroundStyle(session.fps > 55 ? .green : Theme.ember)
                }
            }
            Spacer()
            if let toast = session.toast {
                Text(toast).font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .overlay(Capsule().strokeBorder(session.game.system.color.opacity(0.5)))
                    .shadow(color: session.game.system.color.opacity(0.4), radius: 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(18)
        .animation(.spring(response: 0.35), value: session.toast)
        .allowsHitTesting(false)
    }
}

struct BootView: View {
    let game: Game
    @State private var on = false
    var body: some View {
        VStack(spacing: 14) {
            Text(game.system.shortName).font(Theme.mono(14, .black)).tracking(4).foregroundStyle(game.system.color)
                .shadow(color: game.system.color, radius: on ? 18 : 4)
            Text(game.title).font(Theme.display(26))
            Text("BOOTING CORE").font(Theme.mono(10, .bold)).tracking(3).foregroundStyle(Theme.faint)
                .opacity(on ? 1 : 0.3)
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.7).repeatForever()) { on = true } }
    }
}

struct FailureView: View {
    let game: Game
    let message: String
    let back: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 38)).foregroundStyle(Theme.ember)
                .shadow(color: Theme.ember, radius: 14)
            Text("\(game.title) didn't start").font(Theme.display(24))
            Text(message).font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center).frame(maxWidth: 440)
            Button("Back to Library", action: back).buttonStyle(GlowButtonStyle())
        }
    }
}

// MARK: - Pause menu

enum MenuItem: CaseIterable { case resume, save, load, filter, speed, reset, fullscreen, quit }

struct PauseMenu: View {
    @Environment(AppModel.self) private var model
    @Bindable var session: EmulatorSession
    let keys: KeyCapture

    var body: some View {
        let sys = session.game.system
        HStack(spacing: 34) {
            VStack(alignment: .leading, spacing: 14) {
                ArtworkView(game: session.game)
                    .frame(width: 170, height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: sys.color.opacity(0.5), radius: 26)
                Pill(text: sys.shortName, color: sys.color)
                Text(session.game.title).font(Theme.display(22)).frame(width: 170, alignment: .leading).lineLimit(3)
                Text(session.coreLabel).font(Theme.mono(10)).foregroundStyle(Theme.faint).frame(width: 170, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("PAUSED").font(Theme.mono(11, .bold)).tracking(4).foregroundStyle(sys.color).padding(.bottom, 8)
                ForEach(session.menuItems, id: \.self) { item in
                    MenuRow(item: item, session: session, focused: keys.focus == item, tint: sys.color) {
                        keys.focus = item; keys.activate(item)
                    }
                }
                Text("↑↓ choose · ←→ adjust · ⏎ select · esc resume")
                    .font(Theme.mono(9.5)).foregroundStyle(Theme.faint).padding(.top, 12)
            }
            .frame(width: 340)
        }
        .padding(34)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.panel.opacity(0.82))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(sys.color.opacity(0.35)))
        .shadow(color: .black.opacity(0.6), radius: 40)
    }
}

struct MenuRow: View {
    let item: MenuItem
    @Bindable var session: EmulatorSession
    let focused: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 18).foregroundStyle(focused ? .white : tint)
                Text(title).font(.system(size: 15, weight: focused ? .bold : .medium, design: .rounded))
                Spacer()
                accessory
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background {
                if focused {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(LinearGradient(colors: [tint.opacity(0.85), tint.opacity(0.55)], startPoint: .leading, endPoint: .trailing))
                        .shadow(color: tint.opacity(0.5), radius: 12)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.25), value: focused)
    }

    private var title: String {
        switch item {
        case .resume: "Resume"
        case .save: "Save State"
        case .load: "Load State"
        case .filter: "Display"
        case .speed: "Game Speed"
        case .reset: "Reset Game"
        case .fullscreen: "Toggle Fullscreen"
        case .quit: "Quit to Library"
        }
    }

    private var icon: String {
        switch item {
        case .resume: "play.fill"
        case .save: "square.and.arrow.down.fill"
        case .load: "clock.arrow.circlepath"
        case .filter: session.filter.symbol
        case .speed: "gauge.with.dots.needle.50percent"
        case .reset: "arrow.counterclockwise"
        case .fullscreen: "arrow.up.left.and.arrow.down.right"
        case .quit: "xmark"
        }
    }

    @ViewBuilder private var accessory: some View {
        switch item {
        case .save, .load:
            HStack(spacing: 5) {
                ForEach(session.slots) { slot in
                    let selected = slot.index == session.selectedSlot
                    ZStack {
                        if let img = slot.thumbnail {
                            Image(nsImage: img).resizable().interpolation(.none).scaledToFill()
                        } else {
                            Text("\(slot.index)").font(Theme.mono(9, .bold)).foregroundStyle(Theme.faint)
                        }
                    }
                    .frame(width: 30, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(selected ? Color.white : Theme.stroke, lineWidth: selected ? 1.5 : 1))
                    .onTapGesture { session.selectedSlot = slot.index }
                }
            }
        case .filter:
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold)).opacity(0.5)
                Text(session.filter.label.uppercased()).font(Theme.mono(11, .bold)).frame(minWidth: 72)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).opacity(0.5)
            }
            .onTapGesture { cycleFilter(session) }
        case .speed:
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold)).opacity(0.5)
                    .onTapGesture { session.stepPhoneFPS(by: -1) }
                Text(EmulatorSession.phoneFPSLabel(session.phoneFPS ?? "")).font(Theme.mono(11, .bold)).frame(minWidth: 72)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).opacity(0.5)
                    .onTapGesture { session.stepPhoneFPS(by: 1) }
            }
        default: EmptyView()
        }
    }
}

@MainActor func cycleFilter(_ s: EmulatorSession, by step: Int = 1) {
    let all = DisplayFilter.allCases
    let i = (all.firstIndex(of: s.filter)! + step + all.count) % all.count
    s.setFilter(all[i])
}

/// Routes keyboard and controller input: to the core while playing, to the
/// pause menu while paused.
@MainActor @Observable
final class KeyCapture {
    var focus: MenuItem = .resume
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private weak var session: EmulatorSession?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var padTimer: Timer?
    @ObservationIgnored private var lastPad: UInt16 = 0

    func attach(session: EmulatorSession, model: AppModel) {
        self.session = session
        self.model = model
        InputHub.shared.onHotkey = { [weak self] key in self?.hotkey(key) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, NSApp.keyWindow?.isKind(of: NSPanel.self) != true, !InputHub.shared.captureSuspended else { return event }
            return self.handle(event) ? nil : event
        }
        padTimer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollPad() }
        }
    }

    func detach() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        padTimer?.invalidate()
        InputHub.shared.onHotkey = nil
        InputHub.shared.releaseAll()
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let session else { return false }
        if event.modifierFlags.contains(.command) { return false } // keep menu shortcuts working
        if session.isPaused && event.type == .keyDown {
            return menuKey(event.keyCode)
        }
        if session.isPaused { return event.type != .flagsChanged }
        NSCursor.setHiddenUntilMouseMoves(true)
        switch event.type {
        case .keyDown: return InputHub.shared.handleKey(code: event.keyCode, down: true, isRepeat: event.isARepeat)
        case .keyUp: return InputHub.shared.handleKey(code: event.keyCode, down: false, isRepeat: false)
        case .flagsChanged: return InputHub.shared.handleFlags(code: event.keyCode, flags: event.modifierFlags)
        default: return false
        }
    }

    private func hotkey(_ key: Hotkey) {
        guard let session, session.phase == .running else {
            if case .menu = key { model?.quitGame() }
            return
        }
        switch key {
        case .menu:
            if !session.isPaused { focus = .resume; session.refreshSlots() }
            session.isPaused.toggle()
        case .saveState: session.saveState()
        case .loadState: session.loadState()
        case .fastForward(let on): session.isFastForwarding = on
        case .screenshot: break
        }
    }

    private func menuKey(_ code: UInt16) -> Bool {
        let items = session?.menuItems ?? MenuItem.allCases
        let i = items.firstIndex(of: focus)!
        switch code {
        case 126: focus = items[(i - 1 + items.count) % items.count]
        case 125: focus = items[(i + 1) % items.count]
        case 123: adjust(-1)
        case 124: adjust(1)
        case 36, 76, 49, 7: activate(focus)                    // return, enter, space, X
        case 53, 6: session?.isPaused = false                 // esc, Z
        default:
            // Whatever key the player bound to the pause menu also closes it.
            guard InputHub.shared.action(for: code) == .menu else { return false }
            session?.isPaused = false
        }
        return true
    }

    private func adjust(_ step: Int) {
        guard let session else { return }
        switch focus {
        case .save, .load: session.selectedSlot = (session.selectedSlot - 1 + step + 4) % 4 + 1
        case .filter: cycleFilter(session, by: step)
        case .speed: session.stepPhoneFPS(by: step)
        default: break
        }
    }

    func activate(_ item: MenuItem) {
        guard let session else { return }
        switch item {
        case .resume: session.isPaused = false
        case .save: session.saveState()
        case .load: session.loadState(); session.isPaused = false
        case .filter: cycleFilter(session)
        case .speed: session.stepPhoneFPS(by: 1)
        case .reset: session.reset(); session.isPaused = false
        case .fullscreen: NSApp.keyWindow?.toggleFullScreen(nil)
        case .quit: model?.quitGame()
        }
    }

    /// Controller navigation for the pause menu (edge-triggered).
    private func pollPad() {
        guard let session, session.isPaused else { lastPad = 0; return }
        let snap = InputHub.shared.snapshot()
        var mask: UInt16 = 0
        for p in 0..<4 { mask |= snap.buttons[p] }
        let pressed = mask & ~lastPad
        lastPad = mask
        func hit(_ b: RetroButton) -> Bool { pressed & (1 << b.rawValue) != 0 }
        let items = session.menuItems
        let i = items.firstIndex(of: focus)!
        if hit(.up) { focus = items[(i - 1 + items.count) % items.count] }
        if hit(.down) { focus = items[(i + 1) % items.count] }
        if hit(.left) { adjust(-1) }
        if hit(.right) { adjust(1) }
        if hit(.a) { activate(focus) }
        if hit(.b) { session.isPaused = false }
    }
}
