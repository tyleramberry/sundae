import Foundation

public struct APIError: LocalizedError, Sendable {
    public var status: Int
    public var message: String
    public var body: JSONValue?

    public var errorDescription: String? { message }
}

/// Owns the signed-in session and every call to the Sundae API. Requests
/// carry the Supabase access token as a bearer token (see
/// src/lib/supabase/server.ts), refreshed against Supabase Auth shortly
/// before it expires and once more on a 401.
@MainActor
public final class APIClient {
    public private(set) var session: StoredSession?
    public var serverURL: URL
    public var onSignedOut: (() -> Void)?

    private let urlSession: URLSession
    private var refreshTask: Task<StoredSession, Error>?
    private static let keychainAccount = "session"

    public init(serverURL: URL, urlSession: URLSession = .shared) {
        self.serverURL = serverURL
        self.urlSession = urlSession
        if let data = Keychain.read(Self.keychainAccount) {
            session = try? JSONDecoder().decode(StoredSession.self, from: data)
        }
    }

    public var isSignedIn: Bool { session != nil }

    public func adopt(_ newSession: StoredSession, persist: Bool = true) {
        session = newSession
        if persist, let data = try? JSONEncoder().encode(newSession) {
            Keychain.write(data, account: Self.keychainAccount)
        }
    }

    public func signOut() {
        session = nil
        refreshTask?.cancel()
        refreshTask = nil
        Keychain.delete(Self.keychainAccount)
        onSignedOut?()
    }

    // MARK: Requests

    public func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        try await request("GET", path, query: query, body: nil)
    }

    public func post<T: Decodable>(_ path: String, body: JSONValue) async throws -> T {
        try await request("POST", path, query: [:], body: body)
    }

    public func patch<T: Decodable>(_ path: String, body: JSONValue) async throws -> T {
        try await request("PATCH", path, query: [:], body: body)
    }

    private func request<T: Decodable>(_ method: String, _ path: String, query: [String: String], body: JSONValue?) async throws -> T {
        var (data, status) = try await perform(method, path, query: query, body: body, token: try await validAccessToken())
        if status == 401 {
            let refreshed = try await refresh()
            (data, status) = try await perform(method, path, query: query, body: body, token: refreshed.accessToken)
            if status == 401 {
                signOut()
            }
        }

        guard (200..<300).contains(status) else {
            let errorBody = try? JSONDecoder().decode(JSONValue.self, from: data)
            throw APIError(
                status: status,
                message: errorBody?["error"]?.stringValue ?? "Something went wrong (\(status)). Try again.",
                body: errorBody
            )
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError(status: status, message: "Sundae sent back something unexpected.", body: nil)
        }
    }

    private func perform(_ method: String, _ path: String, query: [String: String], body: JSONValue?, token: String) async throws -> (Data, Int) {
        var components = URLComponents(url: serverURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = 120
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        do {
            let (data, response) = try await urlSession.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError where error.code != .cancelled {
            throw APIError(status: 0, message: "Sundae lost the connection there — try again.", body: nil)
        }
    }

    // MARK: Session refresh

    private func validAccessToken() async throws -> String {
        guard let session else { throw APIError(status: 401, message: "Not signed in", body: nil) }
        if session.expiresSoon() {
            return try await refresh().accessToken
        }
        return session.accessToken
    }

    @discardableResult
    private func refresh() async throws -> StoredSession {
        if let refreshTask { return try await refreshTask.value }
        guard let current = session else { throw APIError(status: 401, message: "Not signed in", body: nil) }

        let task = Task { [urlSession] () throws -> StoredSession in
            var request = URLRequest(url: URL(string: "\(current.supabaseUrl)/auth/v1/token?grant_type=refresh_token")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(current.supabaseAnonKey, forHTTPHeaderField: "apikey")
            request.httpBody = try JSONEncoder().encode(["refresh_token": current.refreshToken])
            let (data, response) = try await urlSession.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else {
                throw APIError(status: 401, message: "Your session expired. Sign in again.", body: nil)
            }
            let body = try JSONDecoder().decode(JSONValue.self, from: data)
            guard let access = body["access_token"]?.stringValue,
                  let refresh = body["refresh_token"]?.stringValue else {
                throw APIError(status: 401, message: "Your session expired. Sign in again.", body: nil)
            }
            let expiresAt = body["expires_at"]?.intValue.map(TimeInterval.init)
                ?? Date().timeIntervalSince1970 + TimeInterval(body["expires_in"]?.intValue ?? 3600)
            var next = current
            next.accessToken = access
            next.refreshToken = refresh
            next.expiresAt = expiresAt
            next.email = body["user"]?["email"]?.stringValue ?? current.email
            return next
        }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let next = try await task.value
            adopt(next)
            return next
        } catch let error as APIError {
            signOut()
            throw error
        }
    }
}
