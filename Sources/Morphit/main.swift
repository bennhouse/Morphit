import AppKit
import SwiftUI

struct MorphitApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Morphit", id: "main") {
            ContentView()
                .environment(model)
        }
        .defaultSize(width: 820, height: 600)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Files…") { MainActions.openPanel() }.keyboardShortcut("o")
            }
            CommandMenu("Convert") {
                Button("Convert All") { model.convertAll() }
                    .disabled(Converter.shared.isRunning || !model.canStart)
                Button("Stop Converting") { Converter.shared.stop() }
                    .disabled(!Converter.shared.isRunning)
                Divider()
                Button("Clear Finished") { Converter.shared.clearFinished() }
                    .disabled(!Converter.shared.jobs.contains(where: \.isFinished))
            }
        }
        Settings {
            SettingsView()
        }
        .windowStyle(.hiddenTitleBar)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            // Studio Matte: always dark, whatever the system appearance.
            NSApp.appearance = NSAppearance(named: .darkAqua)
            ClickAway.install()
            #if DEBUG
            Snapshots.startIfRequested()
            #endif
        }
    }

    /// Files dropped on the Dock icon or opened with "Open With › Morphit".
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { Converter.shared.add(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { TemplateStore.shared.saveImmediately() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = MainActor.assumeIsolated { Converter.shared.isRunning }
        guard running else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "A conversion is in progress"
        a.informativeText = "Quitting stops it. Files not finished yet are discarded; originals are left untouched."
        a.addButton(withTitle: "Quit")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        // Stop, and quit once every conversion has ended and removed its partial file.
        MainActor.assumeIsolated {
            Converter.shared.stop()
            Task { @MainActor in
                while Converter.shared.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
                NSApp.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }
}

// Command-line test modes (the tools are found through MORPHIT_TOOLS outside the app bundle):
//   Morphit --probe FILE
//   Morphit --convert '<template JSON>' [--out DIR] [--cpu low|balanced|maximum] [--trash] FILE...
let args = CommandLine.arguments
if args.count > 1, ["--probe", "--convert", "--plan", "--settings-roundtrip"].contains(args[1]) {
    Task { @MainActor in
        await CLI.run(Array(args.dropFirst()))
        exit(0)
    }
    RunLoop.main.run()
} else {
    MorphitApp.main()
}
