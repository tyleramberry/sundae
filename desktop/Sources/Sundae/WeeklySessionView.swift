import AppKit
import SundaeCore
import SwiftUI

struct WeeklySessionView: View {
    @Environment(AppModel.self) private var model
    let session: WeeklySessionModel

    var body: some View {
        Group {
            switch session.stage {
            case .idle where session.error != nil:
                VStack(spacing: 16) {
                    ErrorBanner(message: session.error ?? "")
                        .frame(maxWidth: 480)
                    Button("Try again") { Task { await session.restart() } }
                        .buttonStyle(PrimaryButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .idle, .checking:
                LoadingView()
            case .limitReached:
                FreeLimitView(limit: session.freeLimit)
            case .written:
                PayoffView(session: session)
            case .prioritize:
                RolePriorityView(session: session)
            case .rolesSetup:
                ChatColumn(session: session, title: "Let’s set up your roles")
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
            case .chatting, .proposing, .confirming, .writing:
                HSplitView {
                    ChatColumn(session: session, title: "Weekly planning session")
                        .frame(minWidth: 340, idealWidth: 440, maxWidth: 720)
                    SessionSidePanel(session: session)
                        .frame(minWidth: 420, maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Weekly session")
        .task { await session.startIfNeeded() }
        .alert(
            conflictTitle,
            isPresented: Binding(get: { session.pendingConflicts != nil }, set: { if !$0 { session.pendingConflicts = nil } })
        ) {
            Button("Write them anyway") { Task { await session.confirm(acceptingConflicts: true) } }
            Button("Cancel", role: .cancel) { session.pendingConflicts = nil }
        } message: {
            Text((session.pendingConflicts ?? []).joined(separator: "\n"))
        }
    }

    private var conflictTitle: String {
        let count = session.pendingConflicts?.count ?? 0
        return "\(count) item\(count == 1 ? "" : "s") overlap\(count == 1 ? "s" : "") something already on your calendar"
    }
}

// MARK: - Chat

private struct ChatColumn: View {
    let session: WeeklySessionModel
    let title: String
    @State private var input = ""
    @State private var reviseInput = ""
    @FocusState private var focused: Bool

    private var isConfirming: Bool { session.stage == .confirming || session.stage == .writing }
    private var busy: Bool { session.sending || session.revising || session.stage == .proposing }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("SUNDAE")
                    .font(.system(size: 11, weight: .medium))
                    .tracking(2)
                    .foregroundStyle(Theme.inkSecondary)
                Text(title)
                    .font(Theme.display(34))
                    .foregroundStyle(Theme.ink)
                if !session.weekLabel.isEmpty {
                    Text(session.weekLabel)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
                if session.stage == .chatting && session.weekConfirmed {
                    Text("This week’s plan is set. Anything else you want to plan for, just ask.")
                        .font(.callout)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 18)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        let turns = session.transcript
                        ForEach(Array(turns.enumerated()), id: \.offset) { index, turn in
                            ChatBubble(turn: turn, showName: turn.from == .engine && (index == 0 || turns[index - 1].from != .engine))
                        }
                        if busy { TypingIndicator() }
                        if let error = session.error { ErrorBanner(message: error) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(20)
                }
                .onChange(of: session.transcript.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
                }
                .onChange(of: busy) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
                }
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            }

            Divider()

            Group {
                if isConfirming {
                    VStack(alignment: .leading, spacing: 10) {
                        ComposeField(
                            text: $reviseInput,
                            placeholder: "Tell Sundae what to change…",
                            disabled: session.revising || session.stage == .writing,
                            focused: $focused
                        ) {
                            let message = reviseInput
                            reviseInput = ""
                            Task { await session.revise(message) }
                        }
                        Button(session.stage == .writing ? "Adding to calendar…" : "Add to calendar") {
                            Task { await session.confirm() }
                        }
                        .buttonStyle(PrimaryButtonStyle(color: Theme.accent))
                        .disabled(session.stage == .writing || session.revising)
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("Writes these blocks to your Google Calendar (⌘↩)")
                    }
                } else {
                    ComposeField(
                        text: $input,
                        placeholder: session.weekConfirmed ? "What else is on your mind this week?" : "Talk to Sundae…",
                        disabled: session.sending || !(session.stage == .chatting || session.stage == .rolesSetup),
                        focused: $focused
                    ) {
                        let message = input
                        input = ""
                        Task { await session.submit(message) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .background(Theme.canvas)
        .onAppear { focused = true }
        .onChange(of: busy) { _, isBusy in if !isBusy { focused = true } }
    }
}

private struct ComposeField: View {
    @Binding var text: String
    let placeholder: String
    let disabled: Bool
    var focused: FocusState<Bool>.Binding
    let onSend: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            TextField(placeholder, text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...5)
                .focused(focused)
                .disabled(disabled)
                .onSubmit(send)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.white, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.border))
            Button("Send", action: send)
                .buttonStyle(PrimaryButtonStyle(color: Theme.accent))
                .disabled(disabled || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func send() {
        guard !disabled, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        onSend()
    }
}

private struct ChatBubble: View {
    let turn: Turn
    let showName: Bool

    var body: some View {
        if turn.from == .user {
            HStack {
                Spacer(minLength: 60)
                Text(turn.text)
                    .textSelection(.enabled)
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 16))
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if showName {
                    HStack(spacing: 6) {
                        Text("S")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Theme.accent, in: Circle())
                        Text("Sundae")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }
                HStack {
                    Text(markdown(turn.text))
                        .textSelection(.enabled)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border))
                    Spacer(minLength: 60)
                }
            }
        }
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

private struct TypingIndicator: View {
    @State private var phase = false

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Theme.inkMuted)
                    .frame(width: 7, height: 7)
                    .opacity(phase ? 1 : 0.3)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(index) * 0.2), value: phase)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
        .onAppear { phase = true }
    }
}

// MARK: - Right panel

private struct SessionSidePanel: View {
    let session: WeeklySessionModel
    @State private var view: PanelView = .plan

    enum PanelView: String, CaseIterable { case plan = "Plan", calendar = "Calendar" }

    var body: some View {
        VStack(spacing: 0) {
            if session.stage == .chatting {
                HStack {
                    Spacer()
                    Picker("", selection: $view) {
                        ForEach(PanelView.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Divider()
            }

            if session.stage == .chatting && view == .plan {
                PlanPanel(session: session)
            } else if session.stage == .chatting {
                WeekCalendarView(
                    events: session.calendarEvents,
                    blocks: session.draftBlocks,
                    weekStart: session.weekStart ?? Date(),
                    colorIndex: session.colorIndex(forRole:)
                )
            } else {
                VSplitView {
                    WeekCalendarView(
                        events: session.calendarEvents,
                        blocks: session.proposedBlocks,
                        weekStart: session.weekStart ?? Date(),
                        colorIndex: session.colorIndex(forRole:)
                    )
                    .frame(minHeight: 320, idealHeight: 560)
                    .layoutPriority(1)
                    ProposedList(session: session)
                        .frame(minHeight: 120, idealHeight: 210, maxHeight: 360)
                }
            }
        }
        .background(.white)
    }
}

private struct PlanPanel: View {
    let session: WeeklySessionModel

    var body: some View {
        let actions = session.planActions.map(ActionInfo.init)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("PLAN SO FAR")
                        .font(.system(size: 11, weight: .medium))
                        .tracking(1.5)
                        .foregroundStyle(Theme.inkSecondary)
                    Text(session.weekConfirmed ? "This week’s plan is live. New items appear here as you add them." : "Each item lands here as Sundae classifies it.")
                        .font(.caption)
                        .foregroundStyle(Theme.inkSecondary)
                }
                ForEach(session.panelRoles, id: \.self) { role in
                    let forRole = actions.filter { $0.role == role }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Circle().fill(Theme.flavor(session.colorIndex(forRole: role))).frame(width: 9, height: 9)
                            Text(role)
                                .font(.system(size: 14, weight: .semibold))
                        }
                        if forRole.isEmpty {
                            Text("Nothing yet")
                                .font(.caption)
                                .foregroundStyle(Theme.inkMuted)
                                .padding(.leading, 17)
                        }
                        ForEach(forRole, id: \.key) { action in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(action.description)
                                        .font(.system(size: 13, weight: .medium))
                                    Spacer()
                                    TypeBadge(type: action.type.rawValue)
                                }
                                if let detail = detail(action) {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(Theme.inkSecondary)
                                }
                            }
                            .padding(10)
                            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 10))
                            .padding(.leading, 17)
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private static let recurrenceDays = ["SU": "Sun", "MO": "Mon", "TU": "Tue", "WE": "Wed", "TH": "Thu", "FR": "Fri", "SA": "Sat"]

    private func detail(_ action: ActionInfo) -> String? {
        var parts: [String] = []
        switch action.recurrencePattern {
        case "daily": parts.append("Repeats daily")
        case "weekdays": parts.append("Repeats weekdays")
        case "weekly": parts.append("Repeats " + action.recurrenceDays.compactMap { Self.recurrenceDays[$0] }.joined(separator: ", "))
        default:
            if !action.weekdays.isEmpty {
                parts.append(action.weekdays.count == 7 ? "Every day" : action.weekdays.sorted().compactMap { Self.weekdays[safe: $0] }.joined(separator: ", "))
            } else if let day = action.weekday, let name = Self.weekdays[safe: day] {
                parts.append(name)
            } else if let cadence = action.cadenceCount, cadence > 1 {
                parts.append("\(cadence)× this week")
            }
        }
        if let time = action.preferredTime { parts.append(time) }
        if let minutes = action.durationMinutes { parts.append("\(minutes) min") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private struct ProposedList: View {
    let session: WeeklySessionModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("PROPOSED ITEMS")
                    .font(.system(size: 11, weight: .medium))
                    .tracking(1.5)
                    .foregroundStyle(Theme.inkSecondary)
                if session.stage == .proposing {
                    ProgressView().controlSize(.small)
                }
                ForEach(Array((session.proposed ?? []).map(ActionInfo.init).enumerated()), id: \.offset) { _, action in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(action.role) · \(action.description)")
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            TypeBadge(type: action.type.rawValue)
                        }
                        if action.type == .project {
                            Text("Tracked with a progress slider in Daily follow-ups — no calendar time.")
                                .font(.caption)
                                .foregroundStyle(Theme.inkSecondary)
                        } else if action.blocks.isEmpty {
                            Text(unplacedHint(action))
                                .font(.caption)
                                .foregroundStyle(Theme.warning)
                        } else {
                            ForEach(Array(action.blocks.enumerated()), id: \.offset) { _, block in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(range(block))
                                        .font(.caption)
                                        .foregroundStyle(Theme.inkSecondary)
                                    if let conflict = block.conflictsWith {
                                        Label("Overlaps \(conflict) — asks before writing", systemImage: "exclamationmark.triangle")
                                            .font(.caption)
                                            .foregroundStyle(Theme.warning)
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func range(_ block: ProposedBlock) -> String {
        let day = block.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let start = block.start.formatted(date: .omitted, time: .shortened)
        let end = block.end.formatted(date: .omitted, time: .shortened)
        return "\(day), \(start)–\(end)"
    }

    private func unplacedHint(_ action: ActionInfo) -> String {
        if let time = session.classified(for: action)?.preferredTime {
            return "You asked for \(time) — that’s already passed this week. The item still saves to this week’s plan; replan it for a real time."
        }
        return "That time has already passed this week. The item still saves to this week’s plan; replan it for a real time."
    }
}

// MARK: - Full-width stages

private struct RolePriorityView: View {
    let session: WeeklySessionModel
    @State private var order: [String] = []
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("New week")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.inkSecondary)
                Text("Which role comes first?")
                    .font(Theme.display(44))
                Text("Sundae suggests starting with the roles that got the least attention last week. Drag to reorder, then start planning.")
                    .foregroundStyle(Theme.inkSecondary)
            }
            List {
                ForEach(order, id: \.self) { role in
                    HStack(spacing: 12) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(Theme.inkMuted)
                        Circle().fill(Theme.flavor(session.roles.firstIndex(of: role) ?? 0)).frame(width: 10, height: 10)
                        Text(role)
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Text(statLabel(role))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    .padding(.vertical, 6)
                }
                .onMove { order.move(fromOffsets: $0, toOffset: $1) }
            }
            .scrollContentBackground(.hidden)
            .frame(maxHeight: CGFloat(order.count) * 46 + 20)
            .background(.white, in: RoundedRectangle(cornerRadius: 14))

            if let error = session.error { ErrorBanner(message: error) }

            Button(saving ? "Saving…" : "Start planning") {
                saving = true
                Task {
                    await session.confirmPriority(order)
                    saving = false
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(saving)
            .keyboardShortcut(.defaultAction)
        }
        .padding(48)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .onAppear {
            if order.isEmpty { order = PlanningLogic.suggestedOrder(session.roles, stats: session.lastWeekStats) }
        }
    }

    private func statLabel(_ role: String) -> String {
        guard let stat = session.lastWeekStats.first(where: { $0.role == role }), let percent = stat.percent else {
            return "no data last week"
        }
        return "\(percent.percentLabel) last week"
    }
}

private struct PayoffView: View {
    @Environment(AppModel.self) private var model
    let session: WeeklySessionModel
    @State private var copied = false

    var body: some View {
        let summary = session.writtenSummary
        let created = summary?.itemsCreated ?? 0
        let already = summary?.alreadyConfirmed ?? false
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("LOCKED IN")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(2)
                        .foregroundStyle(Theme.accent)
                    Text(already ? "This week was already set." : "Your week is set.")
                        .font(Theme.display(56))
                    Text(already
                         ? "The plan below is already on your calendar — nothing to do."
                         : created == 0
                            ? "Everything you planned is tracked in Sundae. No calendar block landed this round — replan any items with a time that hasn’t passed."
                            : "\(created) calendar block\(created == 1 ? "" : "s") landed on your Google Calendar. Everything below is live.")
                        .foregroundStyle(Theme.inkSecondary)
                    if summary?.recapEmailSent == true && !already {
                        Text("A recap of last week — wins, what to improve, and how each role landed — just went out to your inbox.")
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    if let summary, !already, summary.overlappingCount > 0 || summary.unplacedCount > 0 {
                        Text(warningText(summary))
                            .foregroundStyle(Theme.warning)
                    }
                }

                WeekCalendarView(
                    events: session.calendarEvents,
                    blocks: PlanningLogic.proposedBlocks(session.writtenProposed ?? []),
                    weekStart: session.weekStart ?? Date(),
                    colorIndex: session.colorIndex(forRole:)
                )
                .frame(height: 440)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border))

                HStack(spacing: 16) {
                    Button("Close and start your week") {
                        session.closePayoff()
                        model.section = .dashboard
                        model.reload()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Text("Know someone who’d want this?")
                        .foregroundStyle(Theme.inkSecondary)
                    Button(copied ? "Link copied ✓" : "Copy share link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("https://sundaeplanner.com", forType: .string)
                        copied = true
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
            .padding(40)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func warningText(_ summary: WeeklySessionModel.WrittenSummary) -> String {
        var text = ""
        if summary.overlappingCount > 0 {
            let n = summary.overlappingCount
            text += "\(n) block\(n == 1 ? "" : "s") overlap\(n == 1 ? "s" : "") something you already had on your calendar. "
        }
        if summary.unplacedCount > 0 {
            let n = summary.unplacedCount
            text += "\(n) item\(n == 1 ? "" : "s") couldn’t fit this week’s remaining time."
        }
        return text
    }
}

private struct FreeLimitView: View {
    @Environment(AppModel.self) private var model
    let limit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Free plan")
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.inkSecondary)
            Text("You’ve used your \(limit) free weeks.")
                .font(Theme.display(52))
            Text("Subscribe to keep planning every week with Sundae. Your dashboard and daily follow-ups stay available either way.")
                .font(.title3)
                .foregroundStyle(Theme.inkSecondary)
            HStack(spacing: 12) {
                Button("Upgrade in browser") { model.openInBrowser("subscribe") }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Back to dashboard") { model.section = .dashboard }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(56)
        .frame(maxWidth: 720, maxHeight: .infinity, alignment: .leading)
        .frame(maxWidth: .infinity)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
