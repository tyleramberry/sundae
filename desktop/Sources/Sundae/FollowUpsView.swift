import SundaeCore
import SwiftUI

/// The only place a KPI numerator moves: check off a habit/goal, drag a
/// project's slider. Reads the same /api/dashboard payload the rings do.
struct FollowUpsView: View {
    @Environment(AppModel.self) private var model
    @State private var state: LoadState<Void> = .loading
    @State private var groups: [RoleTile] = []
    @State private var saving: Set<String> = []
    @State private var error: String?

    var body: some View {
        Group {
            switch state {
            case .loading:
                LoadingView()
            case .failed(let message):
                VStack { ErrorBanner(message: message).frame(maxWidth: 480) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready:
                content
            }
        }
        .navigationTitle("Daily follow-ups")
        .task(id: model.reloadToken) { await load() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Daily follow-ups")
                        .font(Theme.display(48))
                    Text("Check off what you got done this week. Every change updates your role KPIs on the dashboard right away.")
                        .foregroundStyle(Theme.inkSecondary)
                }

                if let error { ErrorBanner(message: error) }

                if groups.allSatisfy({ $0.items.isEmpty }) {
                    VStack(spacing: 14) {
                        Text("Nothing planned yet this week.")
                            .foregroundStyle(Theme.inkSecondary)
                        Button("Start a weekly session") { model.section = .weeklySession }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(32)
                    .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                }

                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    if !group.items.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Circle().fill(Theme.flavor(index)).frame(width: 10, height: 10)
                                Text(group.role.uppercased())
                                    .font(.system(size: 12, design: .monospaced))
                                    .tracking(1)
                                    .foregroundStyle(Theme.inkSecondary)
                            }
                            ForEach(group.items) { item in
                                FollowUpRow(
                                    item: item,
                                    busy: saving.contains(item.id),
                                    onToggle: { toggle(item, in: index) },
                                    onPercent: { setPercent(item, in: index, to: $0, commit: $1) }
                                )
                            }
                        }
                    }
                }
            }
            .padding(40)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func load() async {
        do {
            let dashboard: DashboardResponse = try await model.api.get("api/dashboard")
            groups = dashboard.roles
            state = .ready(())
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func update(_ item: DashItem, in group: Int, _ change: (inout DashItem) -> Void) {
        guard let index = groups[group].items.firstIndex(where: { $0.id == item.id }) else { return }
        change(&groups[group].items[index])
    }

    private func toggle(_ item: DashItem, in group: Int) {
        let next = !item.done
        update(item, in: group) { $0.done = next }
        Task { await commit(item.id, ["done": .bool(next)]) }
    }

    private func setPercent(_ item: DashItem, in group: Int, to value: Double, commit: Bool) {
        update(item, in: group) { $0.percent = value }
        if commit {
            Task { await self.commit(item.id, ["percent": .int(Int(value.rounded()))]) }
        }
    }

    private func commit(_ id: String, _ patch: [String: JSONValue]) async {
        saving.insert(id)
        defer { saving.remove(id) }
        var body = patch
        body["id"] = .string(id)
        do {
            let _: JSONValue = try await model.api.post("api/weekly-items/log", body: .object(body))
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct FollowUpRow: View {
    let item: DashItem
    let busy: Bool
    let onToggle: () -> Void
    let onPercent: (Double, Bool) -> Void

    var body: some View {
        Group {
            if item.type == .project {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(item.title)
                            .font(.system(size: 14, weight: .medium))
                        Spacer()
                        Text(item.percent.map(\.percentLabel) ?? "—")
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                    }
                    Slider(
                        value: Binding(get: { item.percent ?? 0 }, set: { onPercent($0, false) }),
                        in: 0...100,
                        step: 5,
                        onEditingChanged: { editing in
                            if !editing { onPercent(item.percent ?? 0, true) }
                        }
                    )
                    .disabled(busy)
                    .opacity(item.percent == nil ? 0.6 : 1)
                    Text("PROJECT · COUNTS ONCE IT HITS 100%")
                        .font(.system(size: 10, weight: .medium))
                        .tracking(0.6)
                        .foregroundStyle(Theme.inkMuted)
                }
            } else {
                Button(action: onToggle) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .strokeBorder(item.done ? Theme.pistachio : Theme.border, lineWidth: 2)
                                .background(Circle().fill(item.done ? Theme.pistachio : .clear))
                            if item.done {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.system(size: 14, weight: item.done ? .regular : .medium))
                                .strikethrough(item.done)
                                .foregroundStyle(item.done ? Theme.inkSecondary : Theme.ink)
                            Text(item.type.rawValue.uppercased())
                                .font(.system(size: 10, weight: .medium))
                                .tracking(0.6)
                                .foregroundStyle(Theme.inkMuted)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityAddTraits(item.done ? .isSelected : [])
            }
        }
        .padding(18)
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }
}
