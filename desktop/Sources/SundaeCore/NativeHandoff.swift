import CryptoKit
import Foundation

/// Client half of the sign-in handoff in src/lib/auth/nativeHandoff.ts: the
/// app mints a one-time AES-256-GCM key, sends it only to
/// /auth/native/start over HTTPS, and opens the sealed session the server
/// returns through the `sundae://auth-callback` URL.
public struct NativeHandoff {
    public static let callbackScheme = "sundae"

    public let key: SymmetricKey

    public init(key: SymmetricKey = SymmetricKey(size: .bits256)) {
        self.key = key
    }

    public var encodedKey: String {
        key.withUnsafeBytes { Data($0) }.base64URLEncodedString()
    }

    public func startURL(server: URL) -> URL {
        var components = URLComponents(url: server.appendingPathComponent("auth/native/start"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "key", value: encodedKey)]
        return components.url!
    }

    public func open(callback: URL) throws -> StoredSession {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let error = items.first(where: { $0.name == "error" })?.value {
            throw HandoffError.server(error)
        }
        guard let sealed = items.first(where: { $0.name == "payload" })?.value,
              let combined = Data(base64URLEncoded: sealed) else {
            throw HandoffError.missingPayload
        }
        let plaintext = try AES.GCM.open(AES.GCM.SealedBox(combined: combined), using: key)
        return try JSONDecoder().decode(StoredSession.self, from: plaintext)
    }

    public enum HandoffError: LocalizedError, Equatable {
        case server(String)
        case missingPayload

        public var errorDescription: String? {
            switch self {
            case .server("expired"): return "Sign-in took too long. Please try again."
            case .server: return "Sign-in didn't finish. Please try again."
            case .missingPayload: return "Sign-in returned an unexpected response."
            }
        }
    }
}

/// Supabase session as handed over by /auth/native/complete and persisted
/// in the Keychain. Field names match NativeSessionPayload.
public struct StoredSession: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: TimeInterval
    public var email: String?
    public var supabaseUrl: String
    public var supabaseAnonKey: String

    public init(accessToken: String, refreshToken: String, expiresAt: TimeInterval, email: String?, supabaseUrl: String, supabaseAnonKey: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.email = email
        self.supabaseUrl = supabaseUrl
        self.supabaseAnonKey = supabaseAnonKey
    }

    public func expiresSoon(now: Date = Date(), margin: TimeInterval = 120) -> Bool {
        expiresAt - now.timeIntervalSince1970 < margin
    }
}

public extension Data {
    init?(base64URLEncoded string: String) {
        var base64 = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }

    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
