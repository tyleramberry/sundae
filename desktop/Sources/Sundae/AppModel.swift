import AppKit
import AuthenticationServices
import Observation
import SundaeCore

enum AppSection: String, Hashable, CaseIterable, Identifiable {
    case dashboard, weeklySession, followUps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .weeklySession: return "Weekly session"
        case .followUps: return "Daily follow-ups"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "chart.pie"
        case .weeklySession: return "bubble.left.and.text.bubble.right"
        case .followUps: return "checklist"
        }
    }
}

@Observable
@MainActor
final class AppModel {
    static let defaultServerURL = "https://app.sundaeplanner.com"
    static let serverURLKey = "serverURL"

    let api: APIClient
    var section: AppSection? = .dashboard
    var isSignedIn: Bool
    var email: String?
    var plan: PlanSummary?
    var signingIn = false
    var signInError: String?
    /// Bumped to ask the visible screen to reload (⌘R, after a confirm).
    var reloadToken = 0
    private(set) var weeklySession: WeeklySessionModel

    @ObservationIgnored private let webAuth = WebAuthPresenter()

    init() {
        let api = APIClient(serverURL: Self.configuredServerURL())
        #if DEBUG
        if let injected = DebugSnapshots.injectedSession() { api.adopt(injected, persist: false) }
        #endif
        self.api = api
        self.isSignedIn = api.isSignedIn
        self.email = api.session?.email
        self.weeklySession = WeeklySessionModel(api: api)
        api.onSignedOut = { [weak self] in self?.handleSignedOut() }
        if isSignedIn { Task { await loadPlan() } }
    }

    /// SUNDAE_SERVER_URL wins (handy against `next dev`), then the URL saved
    /// in Settings, then production.
    static func configuredServerURL() -> URL {
        let raw = ProcessInfo.processInfo.environment["SUNDAE_SERVER_URL"]
            ?? UserDefaults.standard.string(forKey: serverURLKey)
            ?? defaultServerURL
        return URL(string: raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))) ?? URL(string: defaultServerURL)!
    }

    var serverURL: URL { api.serverURL }

    func setServerURL(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: trimmed), url.scheme == "https" || url.scheme == "http", url.host != nil else { return }
        UserDefaults.standard.set(trimmed, forKey: Self.serverURLKey)
        guard url != api.serverURL else { return }
        api.serverURL = url
        if isSignedIn { api.signOut() }
    }

    func signIn() async {
        signingIn = true
        signInError = nil
        defer { signingIn = false }
        let handoff = NativeHandoff()
        do {
            try await checkServerSupportsDesktopSignIn()
            let callback = try await webAuth.authenticate(url: handoff.startURL(server: api.serverURL), scheme: NativeHandoff.callbackScheme)
            let session = try handoff.open(callback: callback)
            api.adopt(session)
            email = session.email
            weeklySession = WeeklySessionModel(api: api)
            section = .dashboard
            isSignedIn = true
            await loadPlan()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            signInError = error.localizedDescription
        }
    }

    /// /auth/native/start answers 400 to a request without a key. A 404 means
    /// the server predates desktop sign-in, which would otherwise surface as a
    /// 404 page inside the sign-in sheet.
    private func checkServerSupportsDesktopSignIn() async throws {
        let url = api.serverURL.appendingPathComponent("auth/native/start")
        let status: Int
        do {
            let (_, response) = try await URLSession.shared.data(from: url)
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
        } catch {
            throw SignInError("Couldn’t reach \(api.serverURL.host ?? "the Sundae server"). Check your connection and try again.")
        }
        if status == 404 {
            throw SignInError("\(api.serverURL.host ?? "This server") doesn’t support desktop sign-in yet. Deploy the latest Sundae server, or point Settings → Server at one that has it.")
        }
    }

    func signOut() {
        api.signOut()
    }

    func reload() {
        reloadToken += 1
        Task { await loadPlan() }
    }

    func loadPlan() async {
        let response: PlanResponse? = try? await api.get("api/billing/plan")
        plan = response?.plan
    }

    func openInBrowser(_ path: String) {
        NSWorkspace.shared.open(api.serverURL.appendingPathComponent(path))
    }

    private func handleSignedOut() {
        isSignedIn = false
        email = nil
        plan = nil
        weeklySession = WeeklySessionModel(api: api)
    }
}

struct SignInError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Runs the browser half of sign-in in an ephemeral session, so the
/// handed-over Supabase session is only ever held (and refreshed) by the app.
@MainActor
final class WebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func authenticate(url: URL, scheme: String) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else {
                    continuation.resume(throwing: error ?? ASWebAuthenticationSessionError(.canceledLogin))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            self.session = session
            session.start()
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? NSWindow()
        }
    }
}
