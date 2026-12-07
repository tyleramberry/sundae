import CryptoKit
import Foundation
import Testing
@testable import SundaeCore

struct NativeHandoffTests {
    // Sealed by sealNativePayload in src/lib/auth/nativeHandoff.ts, so this
    // pins the Node <-> CryptoKit wire format.
    let nodeKey = "qZBX0A4pQbcb-tl_00rMsTdnVK_O_2h1td3Hg9thntY"
    let nodeSealed = "iwVs7TJsJXPmG0Y0dbpgOznBTZGxIvKOGv16vesTzjZRUJ4TqqH3BBxY8EaxyljnvcuV0c8Ngf6maOHEsg-0vV90uTtK-Cx26j7ur8mlKQiRr3SN5JfyoTClcfc-aQMhhTj5eEQo72rWfGllqROA6cvB4O2q3zHyathcwF5ET7i50jqq8VAOQGdVGTkz7ayGDJ8BpB-Y2s0H4Y-Nv7OvxvYYMTdF0syc2rsUrnpCmGV2X88uY51HqhXVlwI5O-eFz2QZ5p3uRJ6A65ih"

    @Test func testOpensPayloadSealedByServer() throws {
        let handoff = NativeHandoff(key: SymmetricKey(data: Data(base64URLEncoded: nodeKey)!))
        let session = try handoff.open(callback: URL(string: "sundae://auth-callback?payload=\(nodeSealed)")!)
        #expect(session.accessToken == "aaa.bbb.ccc")
        #expect(session.refreshToken == "rt-123")
        #expect(session.expiresAt == 1_900_000_000)
        #expect(session.email == "user@example.com")
        #expect(session.supabaseUrl == "https://example.supabase.co")
        #expect(session.supabaseAnonKey == "anon-key")
    }

    @Test func testRejectsPayloadWithWrongKey() {
        let handoff = NativeHandoff()
        #expect(throws: (any Error).self) {
            try handoff.open(callback: URL(string: "sundae://auth-callback?payload=\(self.nodeSealed)")!)
        }
    }

    @Test func testSurfacesServerError() {
        #expect(throws: NativeHandoff.HandoffError.server("expired")) {
            try NativeHandoff().open(callback: URL(string: "sundae://auth-callback?error=expired")!)
        }
    }

    @Test func testStartURLCarriesA32ByteKey() {
        let handoff = NativeHandoff()
        let url = handoff.startURL(server: URL(string: "http://localhost:3000")!)
        #expect(url.path == "/auth/native/start")
        let key = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
        #expect(key?.count == 43)
        #expect(Data(base64URLEncoded: key!)?.count == 32)
    }
}

struct JSONValueTests {
    @Test func testRoundTripsUnknownFieldsUnchanged() throws {
        let json = #"{"role":"Dad","description":"Bike ride","type":"habit","cadenceCount":3,"recurrence":{"pattern":"weekly","days":["MO","WE"]},"ratio":0.5,"note":null,"extra":[true,"x"]}"#
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        let reencoded = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
        #expect(value == reencoded)
        #expect(value["cadenceCount"] == .int(3))
        #expect(value["ratio"] == .double(0.5))
        #expect(ActionInfo(value).recurrenceDays == ["MO", "WE"])
    }
}

struct PlanningLogicTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Denver")!
        return c
    }()

    @Test func testDraftBlocksExpandRecurrenceAndSkipUntimedItems() {
        let weekStart = ISODate.parseDay("2026-12-06", calendar: calendar)!
        let actions: [JSONValue] = [
            ["role": "Health", "description": "Run", "type": "habit", "preferredTime": "07:00", "durationMinutes": 30, "recurrence": ["pattern": "weekdays"]],
            ["role": "Work", "description": "Ship it", "type": "goal", "preferredTime": "14:30", "weekday": 3],
            ["role": "Work", "description": "No time yet", "type": "goal", "weekday": 2],
            ["role": "Home", "description": "Garage", "type": "project", "preferredTime": "09:00", "weekday": 6],
        ]
        let blocks = PlanningLogic.draftBlocks(actions, weekStart: weekStart, calendar: calendar)
        #expect(blocks.count == 6)
        #expect(blocks.filter { $0.description == "Run" }.count == 5)
        let goal = blocks.first { $0.description == "Ship it" }!
        let parts = calendar.dateComponents([.day, .hour, .minute], from: goal.start)
        #expect(parts.day == 9)
        #expect(parts.hour == 14)
        #expect(parts.minute == 30)
        #expect(goal.end.timeIntervalSince(goal.start) == 45 * 60)
    }

    @Test func testMergeDedupesOnRoleAndDescription() {
        let committed: [JSONValue] = [["role": "A", "description": "x", "type": "goal"]]
        let round: [JSONValue] = [["role": "A", "description": "x", "type": "habit"], ["role": "B", "description": "x", "type": "goal"]]
        #expect(PlanningLogic.merge(committed: committed, round: round).map { ActionInfo($0).key } == ["A|x", "B|x"])
    }

    @Test func testSuggestedOrderPutsLeastProgressFirst() {
        let stats = [
            RoleStat(role: "Work", numerator: 4, denominator: 4, percent: 100),
            RoleStat(role: "Dad", numerator: 1, denominator: 4, percent: 25),
        ]
        #expect(PlanningLogic.suggestedOrder(["Work", "Dad", "New"], stats: stats) == ["New", "Dad", "Work"])
    }

    @Test func testLooksStalled() {
        #expect(PlanningLogic.looksStalled("Great, that's set."))
        #expect(!PlanningLogic.looksStalled("What time works?"))
        #expect(!PlanningLogic.looksStalled("  "))
    }

    @Test func testCompletionMatchesComputeTs() throws {
        let json = #"[{"id":"1","title":"a","type":"project","done":false,"percent":100},{"id":"2","title":"b","type":"project","done":true,"percent":null},{"id":"3","title":"c","type":"habit","done":true,"percent":null}]"#
        let items = try JSONDecoder().decode([DashItem].self, from: Data(json.utf8))
        #expect(items.map(\.isComplete) == [true, false, true])
    }
}
