import AppKit
import RunsnextClient
import SwiftUI

struct MacPopoverView: View {
    let store: MacStore
    let openWorkspace: () -> Void
    let openBuild: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("runsnext").font(.headline)
                Spacer()
                if store.loadingWorkspace || store.isStarting {
                    ProgressView().controlSize(.small).accessibilityLabel("Loading workspace")
                } else if store.isSignedIn {
                    Button { store.refreshVisible(includeWindowContent: false) } label: {
                        Label("Reload workspace", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                }
            }
            if !store.isStarting {
                if !store.isSignedIn {
                    Text("Open the workspace to sign in.").foregroundStyle(.secondary)
                } else if let error = store.workspaceError {
                    Text(error).foregroundStyle(.secondary)
                }
                if store.isSignedIn {
                    if !store.attention.isEmpty {
                        rows("Needs attention", builds: store.attention)
                    }
                    if !store.recent.isEmpty {
                        rows("Recent runs", builds: store.recent)
                    }
                    if store.attention.isEmpty, store.recent.isEmpty, !store.loadingWorkspace,
                       store.workspaceError == nil {
                        Text("No recent builds").foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            HStack {
                Button(store.isSignedIn ? "Open Workspace" : "Open runsnext", action: openWorkspace)
                    .keyboardShortcut(.defaultAction)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }.buttonStyle(.borderless)
            }
        }
        .padding(14)
        .frame(width: 338)
    }

    private func rows(_ title: String, builds: [BuildSummary]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(builds) { build in
                Button { openBuild(build.id) } label: { MacRunRow(build: build, showProject: true) }
                    .buttonStyle(.borderless)
            }
        }
    }
}
