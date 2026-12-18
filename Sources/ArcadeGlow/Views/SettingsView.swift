import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Library", systemImage: "books.vertical") }
            DisplaySettings().tabItem { Label("Display", systemImage: "tv") }
            ControlsSettings().tabItem { Label("Controls", systemImage: "gamecontroller") }
        }
        .frame(width: 540, height: 520)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage("fetchArtwork") private var fetchArtwork = true

    var body: some View {
        Form {
            Section("ROM folders") {
                if model.library.folders.isEmpty {
                    Text("No folders yet.").foregroundStyle(.secondary)
                }
                ForEach(model.library.folders, id: \.self) { url in
                    HStack {
                        Image(systemName: "folder.fill").foregroundStyle(Theme.rose)
                        Text(url.path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { model.library.remove(folder: url) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                    }
                }
                HStack {
                    Button("Add Folder…") { model.chooseFolder() }
                    Button("Rescan") { Task { await model.library.rescan() } }
                }
            }
            Section("Artwork") {
                Toggle("Download box art from libretro-thumbnails", isOn: $fetchArtwork)
                Text("Looks up art by ROM filename in the libretro-thumbnails project on GitHub. Art from a gamelist.xml next to your ROMs is used first.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct DisplaySettings: View {
    @AppStorage("integerScale") private var integerScale = false
    @AppStorage("showFPS") private var showFPS = false
    @AppStorage("volume") private var volume = 1.0

    var body: some View {
        Form {
            Section("Video") {
                Toggle("Integer scaling (sharpest pixels, adds borders)", isOn: $integerScale)
                Toggle("Show FPS counter", isOn: $showFPS)
                Text("Pick Pixel, Scanlines, CRT or LCD per system from the pause menu (Esc). Handhelds default to LCD, consoles to CRT.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Audio") {
                Slider(value: $volume, in: 0...1) { Text("Volume") }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ControlsSettings: View {
    @State private var bindings = KeyBindings.shared

    var body: some View {
        Form {
            PlayersSection()
            Section("Keyboard") {
                Text("Click a key to change it, then press the new key. Esc cancels.")
                    .font(.caption).foregroundStyle(.secondary)
                if let note = bindings.note {
                    Label(note, systemImage: "arrow.left.arrow.right").font(.caption).foregroundStyle(Theme.cyan)
                }
            }
            ForEach(InputAction.Group.allCases, id: \.self) { group in
                Section(group.rawValue) {
                    ForEach(InputAction.allCases.filter { $0.group == group }, id: \.self) { action in
                        LabeledContent(action.label) { KeyField(action: action, bindings: bindings) }
                    }
                }
            }
            Section("Gamepads") {
                Toggle("Match printed button labels (Xbox A acts as A)", isOn: $bindings.swapFaceButtons)
                Text("Off: buttons follow Nintendo positions, so the bottom button is B. Any controller macOS recognizes works with no setup, up to four players. Home or Select+Start opens the pause menu.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Fullscreen") { Text("Double-click the game or ⌃⌘F").font(.caption).foregroundStyle(.secondary) }
                LabeledContent("Java phone games") { Text("Fixed phone keypad layout").font(.caption).foregroundStyle(.secondary) }
                HStack {
                    Spacer()
                    Button("Restore Defaults") { bindings.restoreDefaults() }.disabled(bindings.isDefault)
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear { bindings.stopRecording() }
    }
}

/// One binding slot: shows the bound keys, or listens for a new one.
private struct KeyField: View {
    let action: InputAction
    let bindings: KeyBindings
    @State private var hovering = false

    private var recording: Bool { bindings.recording == action }

    var body: some View {
        HStack(spacing: 6) {
            if recording && !bindings.keys(for: action).isEmpty {
                Button("Clear") { bindings.clear(action) }
                    .buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary)
            }
            Button {
                if recording { bindings.stopRecording() } else { bindings.startRecording(action) }
            } label: {
                Text(title)
                    .font(Theme.mono(12, recording ? .semibold : .medium))
                    .foregroundStyle(recording ? Theme.rose : (bindings.keys(for: action).isEmpty ? Theme.dim : .primary))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 96, minHeight: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(recording ? Theme.rose.opacity(0.14) : Color.primary.opacity(hovering ? 0.1 : 0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(recording ? Theme.rose.opacity(0.8) : Color.primary.opacity(0.12), lineWidth: recording ? 1 : 0.5)
                    )
                    .shadow(color: recording ? Theme.rose.opacity(0.45) : .clear, radius: 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: recording)
        }
    }

    private var title: String {
        if recording { return "Press a key…" }
        let keys = bindings.keys(for: action)
        return keys.isEmpty ? "None" : keys.map(KeyNames.name).joined(separator: "  ·  ")
    }
}

/// Live list of input devices for the Players section.
@MainActor @Observable
private final class PlayersModel {
    var devices = InputHub.shared.devices
    /// Device that last pressed a button, to tell identical pads apart.
    var active: String?
    var custom = InputHub.shared.hasCustomAssignments
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []
    @ObservationIgnored private var clearTask: Task<Void, Never>?

    init() {
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: .inputDevicesChanged, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                self?.devices = note.object as? [InputDevice] ?? []
                self?.custom = InputHub.shared.hasCustomAssignments
            }
        })
        tokens.append(center.addObserver(forName: .inputDeviceActivity, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.flash(note.object as? String) }
        })
    }

    deinit { tokens.forEach(NotificationCenter.default.removeObserver) }

    private func flash(_ id: String?) {
        active = id
        clearTask?.cancel()
        clearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { self?.active = nil }
        }
    }
}

private struct PlayersSection: View {
    @State private var players = PlayersModel()

    var body: some View {
        Section {
            ForEach(players.devices) { device in
                DeviceRow(device: device, lit: players.active == device.id)
            }
            if players.devices.count == 1 {
                Text("Connect a controller and it shows up here. Two devices on the same player both control it.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Press a button on a controller to see which row it is. Two devices on the same player both control it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            HStack {
                Text("Players")
                Spacer()
                if players.custom {
                    Button("Automatic") { InputHub.shared.resetAssignments() }
                        .buttonStyle(.borderless).font(.caption)
                }
            }
        }
    }
}

private struct DeviceRow: View {
    let device: InputDevice
    let lit: Bool

    private var selection: Binding<Int> {
        Binding(get: { device.port ?? -1 },
                set: { InputHub.shared.assign(device.id, to: $0 < 0 ? nil : $0) })
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: device.isKeyboard ? "keyboard" : "gamecontroller.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(lit ? Theme.cyan : (device.port == nil ? Theme.dim : .primary))
                .shadow(color: lit ? Theme.cyan.opacity(0.9) : .clear, radius: 6)
                .frame(width: 22)
            Text(device.name)
                .lineLimit(1).truncationMode(.middle)
                .foregroundStyle(device.port == nil ? .secondary : .primary)
            Spacer(minLength: 12)
            Picker("Player", selection: selection) {
                ForEach(0..<4) { Text("P\($0 + 1)").tag($0) }
                Text("Off").tag(-1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .animation(.easeOut(duration: 0.15), value: lit)
    }
}
