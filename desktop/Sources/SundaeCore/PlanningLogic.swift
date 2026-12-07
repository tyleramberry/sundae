import Foundation

/// A block drawn on the week grid: either Sundae's proposal (from
/// /api/weekly-session/propose) or a live draft hint derived mid-chat.
public struct GridBlock: Sendable, Equatable, Identifiable {
    public var role: String
    public var description: String
    public var start: Date
    public var end: Date
    public var conflictsWith: String?
    public var isDraft: Bool

    public var id: String { "\(role)|\(description)|\(start.timeIntervalSince1970)" }
}

public enum PlanningLogic {
    /// Committed plan plus this round's actions, deduped on role+description
    /// (mergePlan in weekly-session/page.tsx).
    public static func merge(committed: [JSONValue], round: [JSONValue]) -> [JSONValue] {
        let seen = Set(committed.map { ActionInfo($0).key })
        return committed + round.filter { !seen.contains(ActionInfo($0).key) }
    }

    /// The engine sometimes finishes a role without asking anything; the
    /// web client nudges it on with "Please continue to the next role."
    public static func looksStalled(_ reply: String) -> Bool {
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.contains("?")
    }

    public static func proposedBlocks(_ proposed: [JSONValue]) -> [GridBlock] {
        proposed.map(ActionInfo.init).flatMap { action in
            action.blocks.map {
                GridBlock(role: action.role, description: action.description, start: $0.start, end: $0.end, conflictsWith: $0.conflictsWith, isDraft: false)
            }
        }
    }

    public static func conflictLines(_ proposed: [JSONValue]) -> [String] {
        proposed.map(ActionInfo.init).flatMap { action in
            action.blocks.compactMap { block in
                block.conflictsWith.map { "\(action.role) · \(action.description) — overlaps \($0)" }
            }
        }
    }

    private static let recurrenceDayIndex = ["SU": 0, "MO": 1, "TU": 2, "WE": 3, "TH": 4, "FR": 5, "SA": 6]

    /// Approximate live blocks from classified actions so the calendar fills
    /// in during the chat (buildDraftBlocks in weekly-session/page.tsx). Only
    /// items with both a day and a clock time render; nothing is guessed.
    /// Day indices are weekday numbers (0 = Sunday), offset from `weekStart`
    /// the same way the web client does.
    public static func draftBlocks(_ actions: [JSONValue], weekStart: Date?, calendar: Calendar = .current) -> [GridBlock] {
        guard let weekStart else { return [] }
        var blocks: [GridBlock] = []
        for action in actions.map(ActionInfo.init) where action.type != .project {
            guard let time = action.preferredTime?.trimmingCharacters(in: .whitespaces) else { continue }
            let parts = time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { continue }
            let duration = action.durationMinutes ?? 45

            let days: [Int]
            if action.recurrencePattern == "daily" {
                days = Array(0...6)
            } else if action.recurrencePattern == "weekdays" {
                days = Array(1...5)
            } else if action.recurrencePattern == "weekly", !action.recurrenceDays.isEmpty {
                days = action.recurrenceDays.compactMap { recurrenceDayIndex[$0] }
            } else if !action.weekdays.isEmpty {
                days = Array(Set(action.weekdays.filter { (0...6).contains($0) })).sorted()
            } else if let weekday = action.weekday {
                days = [weekday]
            } else {
                days = []
            }

            for day in days {
                guard let date = calendar.date(byAdding: .day, value: day, to: weekStart),
                      let start = calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: date) else { continue }
                blocks.append(GridBlock(
                    role: action.role,
                    description: action.description,
                    start: start,
                    end: start.addingTimeInterval(TimeInterval(duration * 60)),
                    conflictsWith: nil,
                    isDraft: true
                ))
            }
        }
        return blocks
    }

    /// Appends the reserved Personal role (withPersonalRole in
    /// weeklySessionTypes.ts).
    public static func withPersonalRole(_ roles: [String]) -> [String] {
        roles.contains { $0.trimmingCharacters(in: .whitespaces).lowercased() == "personal" } ? roles : roles + ["Personal"]
    }

    /// Least last-week progress first; roles with no data lead
    /// (suggestedOrder in RolePriorityScreen.tsx).
    public static func suggestedOrder(_ roles: [String], stats: [RoleStat]) -> [String] {
        let byRole = Dictionary(stats.map { ($0.role, $0.percent) }, uniquingKeysWith: { first, _ in first })
        return roles.enumerated().sorted { a, b in
            let ka = (byRole[a.element] ?? nil) ?? -1
            let kb = (byRole[b.element] ?? nil) ?? -1
            return ka == kb ? a.offset < b.offset : ka < kb
        }.map(\.element)
    }
}
