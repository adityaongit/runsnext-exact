import RunsnextClient
import RunsnextDesign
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
            guard changingProjectID == nil else { return }
            changingProjectID = project.id
            Task {
                defer { changingProjectID = nil }
                await store.setWatched(project, watched: value)
            }
        })) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name)
                        .font(RunType.rowTitle)
                        .foregroundStyle(Palette.text)
                    if let repository = project.repository {
                        Text(repository)
                            .font(RunType.rowMeta)
                            .foregroundStyle(Palette.textMuted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    if changingProjectID == project.id { ProgressView().controlSize(.mini) }
                }
                .frame(width: 16)
                .accessibilityHidden(true)
            }
        }
        .disabled(changingProjectID != nil || (!project.isWatched && watchedCount >= store.watchLimit) || store.configuration.isDemo)
        .accessibilityHint(changingProjectID == project.id ? "Saving project selection" : project.isWatched ? "Stop following this project" : "Follow builds and receive alerts for this project")
    }
}
