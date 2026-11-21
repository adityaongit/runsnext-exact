import RunsnextClient
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ProjectMonitoringView: View {
    @Environment(AppStore.self) private var store
    let project: ProjectSummary
    @State private var status: ProjectMonitoring?
    @State private var issued: HookConfiguration?
    @State private var secret = ""
    @State private var busy = false
    @State private var rotating: HookKind?
    @State private var error: String?

    var body: some View {
        List {
            Section {
                if let status {
                    LabeledContent("Mode", value: status.mode.title)
                    if status.mode != .webhook {
                        Button("Use webhooks") { Task { await choose(.webhook) } }
                            .disabled(!status.hooks.contains { $0.kind == .provider && $0.verified })
                    }
                    if status.mode != .manual {
                        Button("Use manual refresh") { Task { await choose(.manual) } }
                    }
                } else if busy {
                    ProgressView("Reading monitoring status…")
                }
            } footer: {
                Text("Use webhooks after a delivery is verified. Manual mode checks the provider when you refresh the project.")
            }
            hookSection(.provider)
            if project.provider == .circleci { hookSection(.circleciSignal) }
            if let error {
                Section {
                    Text(error)
                    Button("Check status") { Task { await run(load) } }
                }
            }
        }
        .disabled(busy)
        .navigationTitle("Monitoring")
        .task { await run(load) }
        .refreshable { await run(load) }
        .confirmationDialog("Replace the signing secret?", isPresented: Binding(
            get: { rotating != nil },
            set: { if !$0 { rotating = nil } }
        ), titleVisibility: .visible) {
            Button("Replace secret", role: .destructive) {
                guard let kind = rotating else { return }
                rotating = nil
                Task { await configure(kind) }
            }
        } message: {
            Text("Update the provider configuration with the new secret to resume delivery.")
        }
    }

    private func hookSection(_ kind: HookKind) -> some View {
        let hook = status?.hooks.first { $0.kind == kind }
        return Section {
            if let hook {
                LabeledContent("Delivery", value: hook.verified ? "Verified" : "Waiting for an event")
                if let delivered = hook.lastDeliveryAt {
                    LabeledContent("Last delivery") { Text(delivered, format: .dateTime.month().day().hour().minute()) }
                }
                if let origin = store.configuration.baseURL {
                    let endpoint = origin.appendingPathComponent("v1/webhooks/\(hook.id)").absoluteString
                    Text(endpoint).font(.caption).textSelection(.enabled)
                    Button("Copy endpoint", systemImage: "doc.on.doc") { UIPasteboard.general.string = endpoint }
                }
            }
            if let issued, issued.kind == kind, let value = issued.secret {
                Button("Copy new signing secret", systemImage: "doc.on.doc") {
                    UIPasteboard.general.setItems([[UTType.plainText.identifier: value]], options: [
                        .localOnly: true, .expirationDate: Date().addingTimeInterval(120)
                    ])
                }
            }
            if project.provider == .vercel, hook != nil {
                SecureField("Vercel signing secret", text: $secret)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(hook?.configured == true ? "Update secret" : "Save secret") {
                    if hook?.configured == true { rotating = kind }
                    else { Task { await configure(kind) } }
                }
                .disabled(secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button(hook == nil ? "Create endpoint" : "Replace secret") {
                    if hook == nil { Task { await configure(kind) } }
                    else { rotating = kind }
                }
                .disabled(status == nil)
            }
        } header: {
            Text(kind == .provider ? "\(project.provider.title) webhook" : "Optional pipeline signals")
        } footer: {
            if project.provider == .vercel {
                Text("Add the endpoint to the project’s Vercel webhook. Select deployment created, succeeded, error, and canceled, then save the secret Vercel gives you.")
            } else if kind == .provider {
                Text("Add the endpoint and secret in CircleCI Project Settings → Webhooks. Select workflow and job completion.")
            } else {
                Text("Use the endpoint and secret in the optional runsnext pipeline step for build starts and approval checks.")
            }
        }
    }

    private func load() async throws { status = try await store.api.projectMonitoring(project.id) }

    private func choose(_ mode: MonitoringMode) async {
        await run {
            status = try await store.api.setMonitoringMode(project.id, mode: mode)
            await store.reloadSettings()
        }
    }

    private func configure(_ kind: HookKind) async {
        await run {
            issued = try await store.api.configureHook(project.id, kind: kind, secret: secret.isEmpty ? nil : secret)
            secret = ""
            try await load()
        }
    }

    private func run(_ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do { try await work() }
        catch is CancellationError {}
        catch { self.error = error.localizedDescription }
    }
}
