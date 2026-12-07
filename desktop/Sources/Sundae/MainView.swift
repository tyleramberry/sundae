import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.section) {
                ForEach(AppSection.allCases) { section in
                    Label(section.title, systemImage: section.icon)
                        .tag(section)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
            .safeAreaInset(edge: .bottom) { AccountFooter() }
        } detail: {
            Group {
                switch model.section ?? .dashboard {
                case .dashboard: DashboardView()
                case .weeklySession: WeeklySessionView(session: model.weeklySession)
                case .followUps: FollowUpsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.canvas)
        }
    }
}

private struct AccountFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            if let plan = model.plan {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.label)
                    if case .free = plan {
                        Button("Upgrade") { model.openInBrowser("subscribe") }
                            .buttonStyle(.link)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            HStack {
                Text(model.email ?? "")
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.signOut()
                } label: {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                }
                .buttonStyle(.borderless)
                .help("Sign out")
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

/// Shared load/error/ready wrapper for the read-mostly screens.
enum LoadState<Value> {
    case loading
    case failed(String)
    case ready(Value)
}

struct LoadingView: View {
    var body: some View {
        ProgressView()
            .controlSize(.small)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
