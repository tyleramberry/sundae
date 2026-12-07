import AppKit
import SwiftUI

@main
struct SundaeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("Sundae", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 960, minHeight: 640)
                .preferredColorScheme(.light)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Go") {
                ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
                    Button(section.title) { model.section = section }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                        .disabled(!model.isSignedIn)
                }
                Divider()
                Button("Reload") { model.reload() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(!model.isSignedIn)
            }
            CommandGroup(after: .appSettings) {
                Button("Sign Out") { model.signOut() }
                    .disabled(!model.isSignedIn)
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .preferredColorScheme(.light)
        }
    }
}

/// A SwiftPM executable launches as a background process unless told
/// otherwise; this makes `swift run` behave like the bundled app.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isSignedIn {
                MainView()
            } else {
                SignInView()
            }
        }
        .background(Theme.canvas)
        .tint(Theme.accent)
        #if DEBUG
        .onAppear { DebugSnapshots.runIfRequested(model) }
        #endif
    }
}
