import Foundation

public enum ActionType: String, Codable, Sendable, CaseIterable {
    case habit, goal, project
}

// MARK: - Dashboard (/api/dashboard, /api/dashboard/summary, /api/dashboard/trend)

public struct DashboardResponse: Decodable, Sendable {
    public var weekStart: String?
    public var weekLabel: String?
    public var roles: [RoleTile]
}

public struct RoleTile: Decodable, Identifiable, Sendable, Equatable {
    public var role: String
    public var numerator: Int
    public var denominator: Int
    public var percent: Double?
    public var items: [DashItem]
    public var id: String { role }
}

public struct DashItem: Decodable, Identifiable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var type: ActionType
    public var done: Bool
    public var percent: Double?

    /// Mirrors isItemComplete in src/lib/kpi/compute.ts.
    public var isComplete: Bool {
        type == .project ? (percent ?? 0) >= 100 : done
    }
}

public struct DashboardSummary: Decodable, Sendable {
    public var lastWeekPercent: Double?
    public var sixWeekAveragePercent: Double?
    public var streakWeeks: Int
    public var masterScore: Double
    public var masterScoreHistory: [ScorePoint]

    public struct ScorePoint: Decodable, Sendable {
        public var weekStart: String
        public var masterScore: Double
    }
}

public struct TrendResponse: Decodable, Sendable {
    public var role: String
    public var currentWeekStart: String?
    public var weeks: [WeekPoint]

    public struct WeekPoint: Decodable, Sendable, Identifiable {
        public var weekStart: String
        public var numerator: Int
        public var denominator: Int
        /// nil means nothing was planned that week -- not the same as 0%.
        public var percent: Double?
        public var id: String { weekStart }
    }
}

public enum PlanSummary: Decodable, Sendable, Equatable {
    case free(completedSessions: Int, limit: Int)
    case subscriber
    case test

    enum CodingKeys: String, CodingKey { case kind, completedSessions, limit }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "subscriber": self = .subscriber
        case "test": self = .test
        default:
            self = .free(
                completedSessions: try c.decodeIfPresent(Int.self, forKey: .completedSessions) ?? 0,
                limit: try c.decodeIfPresent(Int.self, forKey: .limit) ?? 3
            )
        }
    }

    /// Mirrors formatFreePlanUsage in src/lib/weeklySession/freeTier.ts.
    public var label: String {
        switch self {
        case .free(let completed, let limit): return "Free plan · \(min(completed, limit)) of \(limit) sessions used"
        case .subscriber: return "Sundae subscriber"
        case .test: return "Test account · Unlimited"
        }
    }
}

public struct PlanResponse: Decodable, Sendable {
    public var plan: PlanSummary?
}

// MARK: - Weekly session

public struct Turn: Codable, Sendable, Equatable, Identifiable {
    public enum Speaker: String, Codable, Sendable { case engine, user }
    public var from: Speaker
    public var text: String
    public var id = UUID()

    enum CodingKeys: String, CodingKey { case from, text }

    public init(from: Speaker, text: String) {
        self.from = from
        self.text = text
    }
}

public struct RoleStat: Decodable, Sendable, Equatable {
    public var role: String
    public var numerator: Int
    public var denominator: Int
    public var percent: Double?
}

public struct TranscriptResponse: Decodable, Sendable {
    public var weekStart: String?
    public var weekLabel: String?
    public var committedActions: [JSONValue]?
    public var freeTier: FreeTier?
    public var lastWeekStats: [RoleStat]?
    public var transcript: Transcript?

    public struct FreeTier: Decodable, Sendable {
        public var reached: Bool
        public var completedSessions: Int
        public var limit: Int
    }

    public struct Transcript: Decodable, Sendable {
        public var displayTurns: [Turn]?
        public var actionsSoFar: [JSONValue]?
        public var completedThisWeek: Bool?
        public var pendingProposed: [JSONValue]?
        public var pendingSessionActions: [JSONValue]?
    }
}

public struct StepResponse: Decodable, Sendable {
    public var reply: String
    public var action: JSONValue?
    public var actionsSoFar: [JSONValue]?
    public var weekStart: String?
    public var weekLabel: String?
}

public struct EngineStepResponse: Decodable, Sendable {
    public var reply: String
    public var state: JSONValue?
    public var action: JSONValue?
}

public struct ProposeResponse: Decodable, Sendable {
    public var proposed: [JSONValue]
    public var weekStart: String?
    public var weekLabel: String?
}

public struct ReviseResponse: Decodable, Sendable {
    public var reply: String
    public var actions: [JSONValue]
}

public struct ConfirmResponse: Decodable, Sendable {
    public var itemsCreated: Int?
    public var recapEmailSent: Bool?
    public var unplacedCount: Int?
    public var overlappingCount: Int?
    public var alreadyConfirmed: Bool?
    public var message: String?
}

public struct OnboardingAnswersResponse: Decodable, Sendable {
    public var answers: Answers?
    public struct Answers: Decodable, Sendable {
        public var roles: [String]
    }
}

public struct CalendarEventsResponse: Decodable, Sendable {
    public var items: [CalendarEvent]?
}

public struct CalendarEvent: Decodable, Sendable {
    public var id: String?
    public var summary: String?
    public var start: EventTime?
    public var end: EventTime?
    public var status: String?

    public struct EventTime: Decodable, Sendable {
        public var dateTime: String?
        public var date: String?
    }

    public var identifier: String { id ?? "\(summary ?? "")-\(start?.dateTime ?? start?.date ?? "")" }
    public var isAllDay: Bool { start?.dateTime == nil && start?.date != nil }
    public var startDate: Date? { start?.dateTime.flatMap(ISODate.parse) ?? start?.date.flatMap { ISODate.parseDay($0) } }
    public var endDate: Date? { end?.dateTime.flatMap(ISODate.parse) ?? end?.date.flatMap { ISODate.parseDay($0) } }
}

// MARK: - Typed reads over server-owned action JSON

public struct ProposedBlock: Sendable, Equatable {
    public var start: Date
    public var end: Date
    public var conflictsWith: String?
}

/// Read-only view over a ClassifiedAction / PendingProposedAction
/// (src/lib/engine/weeklySessionTypes.ts). `raw` is what goes back to the
/// server.
public struct ActionInfo: Sendable, Equatable {
    public let raw: JSONValue

    public init(_ raw: JSONValue) { self.raw = raw }

    public var role: String { raw["role"]?.stringValue ?? "" }
    public var description: String { raw["description"]?.stringValue ?? "" }
    public var type: ActionType { raw["type"]?.stringValue.flatMap(ActionType.init) ?? .goal }
    public var preferredTime: String? { raw["preferredTime"]?.stringValue }
    public var durationMinutes: Int? { raw["durationMinutes"]?.intValue }
    public var cadenceCount: Int? { raw["cadenceCount"]?.intValue }
    public var weekday: Int? { raw["weekday"]?.intValue }
    public var weekdays: [Int] { raw["weekdays"]?.arrayValue?.compactMap(\.intValue) ?? [] }
    public var recurrencePattern: String? { raw["recurrence"]?["pattern"]?.stringValue }
    public var recurrenceDays: [String] { raw["recurrence"]?["days"]?.arrayValue?.compactMap(\.stringValue) ?? [] }

    public var blocks: [ProposedBlock] {
        (raw["blocks"]?.arrayValue ?? []).compactMap { block in
            guard let start = block["start"]?.stringValue.flatMap(ISODate.parse),
                  let end = block["end"]?.stringValue.flatMap(ISODate.parse) else { return nil }
            return ProposedBlock(start: start, end: end, conflictsWith: block["conflictsWith"]?.stringValue)
        }
    }

    public var key: String { "\(role)|\(description)" }
}

public enum ISODate {
    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let plain = ISO8601DateFormatter()

    public static func parse(_ string: String) -> Date? {
        fractional.date(from: string) ?? plain.date(from: string)
    }

    /// "YYYY-MM-DD" as local midnight, same as parseDateOnly in week.ts.
    public static func parseDay(_ string: String, calendar: Calendar = .current) -> Date? {
        let parts = string.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    public static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
