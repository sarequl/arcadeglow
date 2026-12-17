import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Library", systemImage: "books.vertical") }
            DisplaySettings().tabItem { Label("Display", systemImage: "tv") }
            ControlsSettings().tabItem { Label("Controls", systemImage: "gamecontroller") }
        }
        .frame(width: 520, height: 420)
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
    private let rows: [(String, String)] = [
        ("D-Pad / left stick", "Arrow keys"), ("Right stick (N64 C-buttons)", "I J K L"), ("B / A", "Z / X"), ("Y / X", "A / S"),
        ("L / R", "Q / W"), ("L2 / R2", "E / R"), ("Start", "Return"), ("Select", "Shift or Delete"),
        ("Pause menu", "Esc  ·  Home or Select+Start on a gamepad"), ("Fast-forward", "Hold Tab"),
        ("Save / Load state", "F2 / F4"), ("Fullscreen", "Double-click the game, or ⌃⌘F"),
    ]

    var body: some View {
        Form {
            Section("Keyboard") {
                ForEach(rows, id: \.0) { row in
                    LabeledContent(row.0) { Text(row.1).font(Theme.mono(12)).foregroundStyle(.secondary) }
                }
            }
            Section("Gamepads") {
                Text("Any controller macOS recognizes (Xbox, PlayStation, Switch Pro, 8BitDo, MFi) works with no setup. Up to four players; the face buttons use Nintendo-style positions.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
