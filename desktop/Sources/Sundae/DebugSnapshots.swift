#if DEBUG
import AppKit
import SundaeCore

/// Debug-only harness for exercising the UI without a real account:
///   SUNDAE_DEBUG_SESSION  JSON StoredSession used in memory (never written
///                         to the Keychain), typically against a mock server
///   SUNDAE_SNAPSHOT_DIR   walk every section, write the window to PNGs,
///                         then quit
@MainActor
enum DebugSnapshots {
    static func injectedSession() -> StoredSession? {
        guard let raw = ProcessInfo.processInfo.environment["SUNDAE_DEBUG_SESSION"] else { return nil }
        return try? JSONDecoder().decode(StoredSession.self, from: Data(raw.utf8))
    }

    static func runIfRequested(_ model: AppModel) {
        guard let dir = ProcessInfo.processInfo.environment["SUNDAE_SNAPSHOT_DIR"] else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            let out = URL(fileURLWithPath: dir)
            for section in AppSection.allCases {
                model.section = section
                try? await Task.sleep(for: .seconds(3))
                capture(to: out.appendingPathComponent("\(section.rawValue).png"))
            }
            model.section = .weeklySession
            await model.weeklySession.confirm(acceptingConflicts: true)
            try? await Task.sleep(for: .seconds(2))
            capture(to: out.appendingPathComponent("payoff.png"))
            model.isSignedIn = false
            try? await Task.sleep(for: .seconds(1))
            capture(to: out.appendingPathComponent("signin.png"))
            NSApp.terminate(nil)
        }
    }

    private static func capture(to url: URL) {
        guard let view = NSApp.windows.first(where: { $0.isVisible })?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
