import SwiftUI

struct ProjectWatchToggle: View {
    @Environment(AppStore.self) private var store
    let project: ProjectSummary
    @Binding var changingProjectID: String?

    private var watchedCount: Int { store.projects.filter(\.isWatched).count }

    var body: some View {
        Toggle(isOn: Binding(get: {
            store.projects.first { $0.id == project.id }?.isWatched ?? false
        }, set: { value in
            changingProjectID = project.id
            Task {
                await store.setWatched(project, watched: value)
                changingProjectID = nil
            }
        })) {
            HStack(spacing: 12) {
                if changingProjectID == project.id {
                    ProgressView().frame(width: 22)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name)
                    if let repository = project.repository {
                        Text(repository).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        }
        .disabled(changingProjectID != nil || (!project.isWatched && watchedCount >= store.watchLimit) || store.configuration.isDemo)
        .accessibilityHint(project.isWatched ? "Stop following this project" : "Follow builds and receive alerts for this project")
    }
}
