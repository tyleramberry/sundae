import Foundation
import Observation
import SundaeCore

/// Native port of the weekly-session page's state machine
/// (src/app/(app)/weekly-session/page.tsx). The server owns the
/// conversation; this only sends messages, renders replies, and walks the
/// read -> propose -> confirm -> write flow. Nothing reaches the calendar
/// without an explicit confirm from the user.
@Observable
@MainActor
final class WeeklySessionModel {
    enum Stage: Equatable {
        case idle, checking, rolesSetup, prioritize, chatting, proposing, confirming, writing, written, limitReached
    }

    struct WrittenSummary {
        var itemsCreated: Int
        var recapEmailSent: Bool
        var unplacedCount: Int
        var overlappingCount: Int
        var alreadyConfirmed: Bool
    }

    private(set) var stage: Stage = .idle
    private(set) var turns: [Turn] = []
    private(set) var reviseTurns: [Turn] = []
    private(set) var sending = false
    private(set) var revising = false
    var error: String?

    private(set) var roles: [String] = []
    private(set) var actionsSoFar: [JSONValue] = []
    private(set) var committedActions: [JSONValue] = []
    private(set) var sessionActions: [JSONValue] = []
    private(set) var proposed: [JSONValue]?
    private(set) var weekConfirmed = false
    private(set) var freeLimit = 3
    private(set) var lastWeekStats: [RoleStat] = []
    private(set) var calendarEvents: [CalendarEvent] = []
    private(set) var weekStart: Date?
    private(set) var weekLabel = ""
    private(set) var writtenProposed: [JSONValue]?
    private(set) var writtenSummary: WrittenSummary?

    /// Set when confirm() finds blocks overlapping real events; the view
    /// asks the user, then calls confirm(acceptingConflicts: true).
    var pendingConflicts: [String]?

    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private var engineState: JSONValue?
    @ObservationIgnored private var confirmInFlight = false

    init(api: APIClient) {
        self.api = api
    }

    private var timeZone: JSONValue { .string(TimeZone.current.identifier) }

    var planActions: [JSONValue] { PlanningLogic.merge(committed: committedActions, round: actionsSoFar) }
    var panelRoles: [String] { PlanningLogic.withPersonalRole(roles) }
    var draftBlocks: [GridBlock] { PlanningLogic.draftBlocks(planActions, weekStart: weekStart) }
    var proposedBlocks: [GridBlock] { PlanningLogic.proposedBlocks(proposed ?? []) }

    /// Engine turns plus, once a proposal is up, Sundae's lock-in question and
    /// the revision conversation, as one continuous transcript.
    var transcript: [Turn] {
        guard stage == .confirming || stage == .writing, let proposed else { return turns }
        let prompt = PlanningLogic.conflictLines(proposed).isEmpty
            ? "Take a look — want to change anything, or should I add this to your calendar?"
            : "Take a look — I’ve flagged a few blocks that overlap what’s already on your calendar. Want to change anything, or should I add this to your calendar?"
        return turns + [Turn(from: .engine, text: prompt)] + reviseTurns
    }

    func colorIndex(forRole role: String) -> Int {
        panelRoles.firstIndex(of: role) ?? role.unicodeScalars.reduce(0) { $0 + Int($1.value) }
    }

    func classified(for action: ActionInfo) -> ActionInfo? {
        sessionActions.map(ActionInfo.init).first { $0.key == action.key }
    }

    // MARK: Bootstrap

    func startIfNeeded() async {
        guard stage == .idle else { return }
        stage = .checking
        error = nil
        do {
            let onboarding: OnboardingAnswersResponse = try await api.get("api/onboarding/complete")
            guard let declared = onboarding.answers?.roles, !declared.isEmpty else {
                stage = .rolesSetup
                await sendRoles("")
                return
            }
            roles = declared
            let transcript: TranscriptResponse = try await api.get("api/weekly-session/transcript", query: ["timeZone": TimeZone.current.identifier])
            applyWeekMeta(weekStart: transcript.weekStart, weekLabel: transcript.weekLabel)
            if let freeTier = transcript.freeTier, freeTier.reached {
                freeLimit = freeTier.limit
                stage = .limitReached
                return
            }
            committedActions = transcript.committedActions ?? []
            Task { await loadCalendarEvents() }

            if let saved = transcript.transcript, let displayTurns = saved.displayTurns, !displayTurns.isEmpty {
                turns = displayTurns
                actionsSoFar = saved.actionsSoFar ?? []
                weekConfirmed = saved.completedThisWeek ?? false
                if let pending = saved.pendingProposed, !pending.isEmpty {
                    proposed = pending
                    sessionActions = saved.pendingSessionActions ?? []
                    stage = .confirming
                } else {
                    stage = .chatting
                }
            } else if declared.count >= 2, let stats = transcript.lastWeekStats {
                lastWeekStats = stats
                stage = .prioritize
            } else {
                stage = .chatting
                await send("")
            }
        } catch {
            self.error = error.localizedDescription
            stage = .idle
        }
    }

    func restart() async {
        stage = .idle
        turns = []
        reviseTurns = []
        actionsSoFar = []
        sessionActions = []
        proposed = nil
        engineState = nil
        await startIfNeeded()
    }

    private func applyWeekMeta(weekStart: String?, weekLabel: String?) {
        if let weekLabel, !weekLabel.isEmpty { self.weekLabel = weekLabel }
        if let date = weekStart.flatMap({ ISODate.parseDay($0) }) { self.weekStart = date }
    }

    func loadCalendarEvents() async {
        var query: [String: String] = [:]
        if let weekStart { query["weekStart"] = ISODate.dayString(weekStart) }
        if let response: CalendarEventsResponse = try? await api.get("api/calendar/events", query: query) {
            calendarEvents = (response.items ?? []).filter { $0.status != "cancelled" }
        }
    }

    // MARK: Stage 0 -- roles setup (first-ever session)

    func submit(_ message: String) async {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !sending else { return }
        if stage == .rolesSetup {
            await sendRoles(trimmed)
        } else if stage == .chatting {
            await send(trimmed)
        }
    }

    private func sendRoles(_ message: String) async {
        if !message.isEmpty { turns.append(Turn(from: .user, text: message)) }
        sending = true
        error = nil
        defer { sending = false }
        do {
            let response: EngineStepResponse = try await api.post("api/engine/step", body: [
                "message": .string(message),
                "state": engineState ?? .null,
            ])
            turns.append(Turn(from: .engine, text: response.reply))
            engineState = response.state
            if response.action?["type"]?.stringValue == "complete" {
                let rolesFromEngine = response.action?["roles"]?.arrayValue?.compactMap(\.stringValue) ?? []
                await finishRolesSetup(roles: rolesFromEngine, answers: response.action?["answers"] ?? .array([]))
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func finishRolesSetup(roles newRoles: [String], answers: JSONValue) async {
        do {
            let _: JSONValue = try await api.post("api/onboarding/complete", body: [
                "roles": .array(newRoles.map { .string($0) }),
                "answers": answers,
            ])
        } catch {
            self.error = (error as? APIError)?.message ?? "Couldn’t save your roles — try confirming again."
            return
        }
        turns = [Turn(from: .engine, text: "Roles are set. Let’s plan your week.")]
        roles = newRoles
        stage = .chatting
        Task { await loadCalendarEvents() }
        sending = false
        await send("")
    }

    // MARK: Role priority (once per new week)

    func confirmPriority(_ order: [String]) async {
        if order != roles {
            do {
                let _: JSONValue = try await api.patch("api/onboarding/roles", body: ["roles": .array(order.map { .string($0) })])
            } catch {
                self.error = error.localizedDescription
                return
            }
        }
        roles = order
        stage = .chatting
        await send("")
    }

    // MARK: Stages 1-3 -- the planning conversation

    private func send(_ message: String, autoContinue: Bool = false) async {
        if !message.isEmpty { turns.append(Turn(from: .user, text: message)) }
        sending = true
        error = nil
        var continueToNextRole = false
        do {
            let response: StepResponse = try await api.post("api/weekly-session/step", body: [
                "message": .string(message),
                "timeZone": timeZone,
            ])
            applyWeekMeta(weekStart: response.weekStart, weekLabel: response.weekLabel)
            turns.append(Turn(from: .engine, text: response.reply))
            if let actions = response.actionsSoFar { actionsSoFar = actions }

            if response.action?["type"]?.stringValue == "complete" {
                sending = false
                await propose(response.action?["actions"]?.arrayValue ?? [])
                return
            }
            continueToNextRole = !autoContinue && !weekConfirmed && PlanningLogic.looksStalled(response.reply)
        } catch let apiError as APIError where apiError.status == 402 && apiError.body?["code"]?.stringValue == "free_limit_reached" {
            if let limit = apiError.body?["limit"]?.intValue { freeLimit = limit }
            stage = .limitReached
        } catch {
            self.error = error.localizedDescription
        }
        if continueToNextRole {
            await send("Please continue to the next role.", autoContinue: true)
        } else {
            sending = false
        }
    }

    private func fetchProposed(_ actions: [JSONValue]) async -> [JSONValue]? {
        do {
            let response: ProposeResponse = try await api.post("api/weekly-session/propose", body: [
                "actions": .array(actions),
                "timeZone": timeZone,
            ])
            applyWeekMeta(weekStart: response.weekStart, weekLabel: response.weekLabel)
            return response.proposed
        } catch {
            self.error = (error as? APIError).map { $0.status == 0 ? "Lost the connection proposing calendar blocks — your answers aren’t lost, try again." : $0.message }
                ?? "Couldn’t propose calendar blocks — your answers aren’t lost."
            return nil
        }
    }

    private func propose(_ actions: [JSONValue]) async {
        sessionActions = actions
        stage = .proposing
        guard let result = await fetchProposed(actions) else {
            stage = .chatting
            return
        }
        proposed = result
        stage = .confirming
    }

    /// Confirm-screen revision: Sundae revises the classified actions and the
    /// blocks re-propose in place. Still nothing written.
    func revise(_ message: String) async {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !revising, stage == .confirming else { return }
        reviseTurns.append(Turn(from: .user, text: trimmed))
        revising = true
        error = nil
        defer { revising = false }
        do {
            let response: ReviseResponse = try await api.post("api/weekly-session/revise", body: [
                "actions": .array(sessionActions),
                "message": .string(trimmed),
                "timeZone": timeZone,
            ])
            reviseTurns.append(Turn(from: .engine, text: response.reply))
            sessionActions = response.actions
            actionsSoFar = response.actions
            if let result = await fetchProposed(response.actions) { proposed = result }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The one path from this app to a calendar write. Overlaps with real
    /// events are surfaced first and need an explicit yes.
    func confirm(acceptingConflicts: Bool = false) async {
        guard let proposed, !confirmInFlight, stage == .confirming else { return }
        let conflicts = PlanningLogic.conflictLines(proposed)
        if !conflicts.isEmpty && !acceptingConflicts {
            pendingConflicts = conflicts
            return
        }
        pendingConflicts = nil
        confirmInFlight = true
        defer { confirmInFlight = false }
        stage = .writing
        error = nil
        do {
            let response: ConfirmResponse = try await api.post("api/weekly-session/confirm", body: [
                "proposed": .array(proposed),
                "timeZone": timeZone,
            ])
            writtenProposed = proposed
            writtenSummary = WrittenSummary(
                itemsCreated: response.itemsCreated ?? 0,
                recapEmailSent: response.recapEmailSent ?? false,
                unplacedCount: response.unplacedCount ?? 0,
                overlappingCount: response.overlappingCount ?? 0,
                alreadyConfirmed: response.alreadyConfirmed ?? false
            )
            weekConfirmed = true
            committedActions = PlanningLogic.merge(committed: committedActions, round: sessionActions)
            actionsSoFar = []
            sessionActions = []
            self.proposed = nil
            reviseTurns = []
            stage = .written
            await loadCalendarEvents()
        } catch let apiError as APIError {
            error = apiError.status == 0
                ? "Lost the connection while writing to your calendar — check your calendar before confirming again."
                : apiError.message
            stage = .confirming
        } catch {
            self.error = error.localizedDescription
            stage = .confirming
        }
    }

    func closePayoff() {
        writtenProposed = nil
        writtenSummary = nil
        stage = .chatting
    }
}
