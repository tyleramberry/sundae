import Charts
import SundaeCore
import SwiftUI
import UniformTypeIdentifiers

struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @State private var state: LoadState<DashboardResponse> = .loading
    @State private var roles: [RoleTile] = []
    @State private var summary: DashboardSummary?
    @State private var orderError: String?
    @State private var trendRole: String?

    var body: some View {
        Group {
            switch state {
            case .loading:
                LoadingView()
            case .failed(let message):
                VStack { ErrorBanner(message: message).frame(maxWidth: 480) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready(let dashboard):
                content(weekLabel: dashboard.weekLabel)
            }
        }
        .navigationTitle("Dashboard")
        .task(id: model.reloadToken) { await load() }
        .sheet(item: Binding(get: { trendRole.map(RoleRef.init) }, set: { trendRole = $0?.role })) { ref in
            TrendView(role: ref.role, color: Theme.flavor(roles.firstIndex { $0.role == ref.role } ?? 0))
                .environment(model)
        }
    }

    private func content(weekLabel: String?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HStack(alignment: .bottom) {
                    Text(weekLabel ?? "This week")
                        .font(Theme.display(48))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Button("New weekly session") { model.section = .weeklySession }
                        .buttonStyle(PrimaryButtonStyle())
                }

                if let orderError { ErrorBanner(message: orderError) }

                if let summary { ScoreHero(summary: summary) }

                if roles.isEmpty {
                    EmptyCard(text: "No roles yet. Start a weekly session to set them up.")
                } else if !roles.contains(where: { $0.denominator > 0 }) {
                    EmptyCard(text: "Nothing planned yet this week. Start a weekly session to fill it in.")
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 28) {
                    ForEach(Array(roles.enumerated()), id: \.element.id) { index, tile in
                        RoleRingTile(tile: tile, color: Theme.flavor(index)) { trendRole = tile.role }
                            .draggable(tile.role)
                            .dropDestination(for: String.self) { dropped, _ in
                                guard let from = dropped.first else { return false }
                                Task { await move(from, onto: tile.role) }
                                return true
                            }
                    }
                }

                StatsRow(summary: summary)

                if let insight = roleInsight {
                    Text(insight)
                        .font(.callout)
                        .foregroundStyle(Theme.inkSecondary)
                }

                TypeBreakdownView(roles: roles)
            }
            .padding(40)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var roleInsight: String? {
        let ranked = roles.filter { $0.denominator > 0 && $0.percent != nil }
        guard ranked.count >= 2,
              let strongest = ranked.max(by: { $0.percent! < $1.percent! }),
              let weakest = ranked.min(by: { $0.percent! < $1.percent! }) else { return nil }
        if strongest.role == weakest.role || strongest.percent == weakest.percent {
            return "All roles even at \(strongest.percent!.percentLabel) this week."
        }
        return "Strongest this week: \(strongest.role) (\(strongest.percent!.percentLabel)) · Needs attention: \(weakest.role) (\(weakest.percent!.percentLabel))"
    }

    private func load() async {
        if case .ready = state {} else { state = .loading }
        async let summaryResult: DashboardSummary? = try? model.api.get("api/dashboard/summary")
        do {
            let dashboard: DashboardResponse = try await model.api.get("api/dashboard")
            roles = dashboard.roles
            state = .ready(dashboard)
        } catch {
            state = .failed(error.localizedDescription)
        }
        summary = await summaryResult
    }

    /// Drag-to-reorder, persisted to the same role list /api/dashboard reads
    /// its order from. Reverts if the server rejects it.
    private func move(_ role: String, onto target: String) async {
        guard role != target,
              let from = roles.firstIndex(where: { $0.role == role }),
              let to = roles.firstIndex(where: { $0.role == target }) else { return }
        let previous = roles
        withAnimation(.snappy) {
            let moved = roles.remove(at: from)
            roles.insert(moved, at: to)
        }
        orderError = nil
        do {
            let _: JSONValue = try await model.api.patch("api/onboarding/roles", body: ["roles": .array(roles.map { .string($0.role) })])
        } catch {
            orderError = error.localizedDescription
            withAnimation { roles = previous }
        }
    }
}

private struct RoleRef: Identifiable {
    let role: String
    var id: String { role }
}

private struct EmptyCard: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(Theme.inkSecondary)
            .frame(maxWidth: .infinity)
            .padding(28)
            .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }
}

private struct ScoreHero: View {
    let summary: DashboardSummary

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Weekly score")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
                Text("\(Int(summary.masterScore.rounded()))")
                    .font(Theme.display(110))
                    .monospacedDigit()
                    .foregroundStyle(Theme.strawberry)
            }
            Spacer()
            let values = summary.masterScoreHistory.map(\.masterScore) + [summary.masterScore]
            if values.count > 1 {
                Chart(Array(values.enumerated()), id: \.offset) { index, value in
                    LineMark(x: .value("Week", index), y: .value("Score", value))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Theme.strawberry)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                    if index == values.count - 1 {
                        PointMark(x: .value("Week", index), y: .value("Score", value))
                            .foregroundStyle(Theme.strawberry)
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: 0...100)
                .frame(width: 240, height: 70)
                .accessibilityLabel("Master score over the last \(values.count) weeks")
            }
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 30)
        .background(Theme.night, in: RoundedRectangle(cornerRadius: 28))
    }
}

struct KpiRing: View {
    let numerator: Int
    let denominator: Int
    let percent: Double?
    let color: Color
    var size: CGFloat = 120

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: size * 0.1)
            Circle()
                .trim(from: 0, to: CGFloat((percent ?? 0) / 100))
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: percent)
            VStack(spacing: 0) {
                Text(percent.map(\.percentLabel) ?? "—")
                    .font(.system(size: size * 0.22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text(denominator == 0 ? "nothing planned" : "\(numerator) of \(denominator)")
                    .font(.system(size: size * 0.09))
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct RoleRingTile: View {
    let tile: RoleTile
    let color: Color
    let onOpenTrend: () -> Void
    @State private var showingItems = false

    var body: some View {
        VStack(spacing: 10) {
            Button {
                showingItems.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.inkMuted)
                        .help("Drag to reorder")
                    Text(tile.role)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showingItems, arrowEdge: .bottom) {
                RoleItemsPopover(items: tile.items)
            }

            Button(action: onOpenTrend) {
                KpiRing(numerator: tile.numerator, denominator: tile.denominator, percent: tile.percent, color: color)
            }
            .buttonStyle(.plain)
            .help("View \(tile.role)’s 6-week trend")
        }
        .frame(maxWidth: .infinity)
    }
}

private struct RoleItemsPopover: View {
    let items: [DashItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if items.isEmpty {
                Text("Nothing planned this week.")
                    .foregroundStyle(Theme.inkSecondary)
            }
            ForEach(items) { item in
                HStack {
                    Text(item.title)
                        .strikethrough(item.isComplete)
                        .foregroundStyle(item.isComplete ? Theme.inkSecondary : Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 12)
                    Text(statusLabel(item))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                        .textCase(.uppercase)
                }
            }
        }
        .font(.system(size: 12))
        .padding(14)
        .frame(width: 260)
    }

    private func statusLabel(_ item: DashItem) -> String {
        if item.type == .project { return item.percent.map(\.percentLabel) ?? "—" }
        return item.isComplete ? "done" : item.type.rawValue
    }
}

private struct StatsRow: View {
    let summary: DashboardSummary?

    var body: some View {
        HStack(spacing: 16) {
            stat("Streak", value: summary.map { "\($0.streakWeeks)" } ?? "–",
                 sublabel: summary.map { $0.streakWeeks == 1 ? "week" : "weeks running" })
            stat("Last week", value: summary?.lastWeekPercent?.percentLabel ?? "–",
                 sublabel: summary.map { $0.lastWeekPercent == nil ? "nothing planned" : "completion rate" })
            stat("6-week average", value: summary?.sixWeekAveragePercent?.percentLabel ?? "–",
                 sublabel: summary.map { $0.sixWeekAveragePercent == nil ? "no data yet" : "completion rate" })
        }
    }

    private func stat(_ label: String, value: String, sublabel: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.inkSecondary)
            Text(value)
                .font(Theme.display(36))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
            if let sublabel {
                Text(sublabel)
                    .font(.callout)
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct TypeBreakdownView: View {
    let roles: [RoleTile]

    var body: some View {
        let items = roles.flatMap(\.items)
        HStack(spacing: 16) {
            ForEach(ActionType.allCases, id: \.self) { type in
                let ofType = items.filter { $0.type == type }
                let done = ofType.filter(\.isComplete).count
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TypeBadge(type: type.rawValue)
                        Spacer()
                        Text("\(done) of \(ofType.count)")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    ProgressView(value: ofType.isEmpty ? 0 : Double(done), total: Double(max(ofType.count, 1)))
                        .tint(Theme.typeColor(type.rawValue))
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
            }
        }
    }
}

struct TrendView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let role: String
    let color: Color
    @State private var state: LoadState<TrendResponse> = .loading

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("6-week trend")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.inkSecondary)
                    Text(role)
                        .font(Theme.display(34))
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            switch state {
            case .loading:
                LoadingView().frame(height: 260)
            case .failed(let message):
                ErrorBanner(message: message)
            case .ready(let trend) where trend.weeks.isEmpty:
                Text("No weeks with \(role) items yet.")
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: 260)
            case .ready(let trend):
                Chart(trend.weeks) { week in
                    BarMark(
                        x: .value("Week", weekLabel(week.weekStart)),
                        y: .value("Completion", week.percent ?? 0)
                    )
                    .foregroundStyle(week.weekStart == trend.currentWeekStart ? color : color.opacity(0.55))
                    .cornerRadius(6)
                    .annotation(position: .top) {
                        Text(week.percent.map(\.percentLabel) ?? "no data")
                            .font(.caption2)
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis { AxisMarks(values: [0, 25, 50, 75, 100]) { AxisGridLine(); AxisValueLabel() } }
                .frame(height: 260)
                Text("Completion percentage per week. The current week is live; weeks with nothing planned show as “no data”, not 0%.")
                    .font(.caption)
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .padding(28)
        .frame(width: 560)
        .background(Theme.canvas)
        .task {
            do {
                state = .ready(try await model.api.get("api/dashboard/trend", query: ["role": role]))
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func weekLabel(_ weekStart: String) -> String {
        guard let date = ISODate.parseDay(weekStart) else { return weekStart }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}
