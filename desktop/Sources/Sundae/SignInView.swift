import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Sundae")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.inkSecondary)
            Text("Let’s plan\nyour week.")
                .font(Theme.display(72))
                .foregroundStyle(Theme.ink)
                .lineSpacing(-8)
            Text("Sign in with Google. Sundae reads your calendar to find open time, and only adds blocks you confirm.")
                .font(.title3)
                .foregroundStyle(Theme.inkSecondary)
                .frame(maxWidth: 460, alignment: .leading)
            if let error = model.signInError {
                ErrorBanner(message: error)
                    .frame(maxWidth: 460)
            }
            Button {
                Task { await model.signIn() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "g.circle.fill")
                        .font(.system(size: 18))
                    Text(model.signingIn ? "Waiting for Google…" : "Continue with Google")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.signingIn)
            .keyboardShortcut(.defaultAction)

            Text("Connected to \(model.serverURL.host ?? model.serverURL.absoluteString)")
                .font(.caption)
                .foregroundStyle(Theme.inkMuted)
        }
        .padding(64)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var serverURL = ""

    var body: some View {
        Form {
            Section("Server") {
                TextField("Sundae server", text: $serverURL, prompt: Text(AppModel.defaultServerURL))
                    .onSubmit { model.setServerURL(serverURL) }
                HStack {
                    Button("Use production") {
                        serverURL = AppModel.defaultServerURL
                        model.setServerURL(serverURL)
                    }
                    Button("Use localhost:3000") {
                        serverURL = "http://localhost:3000"
                        model.setServerURL(serverURL)
                    }
                    Spacer()
                    Button("Save") { model.setServerURL(serverURL) }
                        .keyboardShortcut(.defaultAction)
                }
                Text("Changing the server signs you out.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Account") {
                if model.isSignedIn {
                    LabeledContent("Signed in as", value: model.email ?? "—")
                    if let plan = model.plan {
                        LabeledContent("Plan", value: plan.label)
                    }
                    HStack {
                        Button("Manage billing…") { model.openInBrowser("subscribe") }
                        Spacer()
                        Button("Sign Out", role: .destructive) { model.signOut() }
                    }
                } else {
                    Text("Not signed in.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onAppear { serverURL = model.serverURL.absoluteString }
    }
}
