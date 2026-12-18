import SwiftUI

@main
struct ArcadeGlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel

    init() {
        // The Java phone core runs games in a child `java` process; without this
        // macOS gives it its own Dock icon and menu bar.
        setenv("JAVA_TOOL_OPTIONS", "-Dapple.awt.UIElement=true", 0)
        LegacyMigration.migrateDefaults()
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup("ArcadeGlow", id: "main") {
            RootView()
                .environment(model)
                .background(WindowConfigurator())
                .frame(minWidth: 900, minHeight: 600)
                .preferredColorScheme(.dark)
        }
        // A normal title bar made transparent, NOT .hiddenTitleBar. With content under
        // the title bar, AppKit recomputes drag regions from SwiftUI's hit-test tree
        // every display cycle, and on macOS 27 that loops until it throws
        // "needing another Update Structural Regions pass" and aborts the app.
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add ROM Folder…") { model.chooseFolder() }.keyboardShortcut("o")
                Button("Rescan Library") { Task { await model.library.rescan() } }.keyboardShortcut("r", modifiers: [.command, .shift])
            }
            CommandMenu("Game") {
                Button("Play Demo") { model.play(.demo) }.disabled(model.session != nil)
                Divider()
                Button("Pause Menu") { model.session?.isPaused.toggle() }.keyboardShortcut("p").disabled(model.session == nil)
                Button("Save State") { model.session?.saveState() }.disabled(model.session == nil)
                Button("Load State") { model.session?.loadState() }.disabled(model.session == nil)
                Button("Reset") { model.session?.reset() }.disabled(model.session == nil)
                Divider()
                Button("Quit to Library") { model.quitGame() }.keyboardShortcut("w", modifiers: [.command, .shift]).disabled(model.session == nil)
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .preferredColorScheme(.dark)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // `swift run` launches us as a bare binary; make sure we behave like an app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Makes the standard title bar blend into the app: transparent, no title, ink
/// background. Content stays below the title bar (no full-size content view).
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ConfiguringView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ConfiguringView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window else { return }
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.styleMask.remove(.fullSizeContentView)
            w.backgroundColor = NSColor(Theme.panel)
            w.isMovableByWindowBackground = false
        }
    }
}
