import SwiftUI

@main
struct AfterglowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("Afterglow", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 900, minHeight: 600)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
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
