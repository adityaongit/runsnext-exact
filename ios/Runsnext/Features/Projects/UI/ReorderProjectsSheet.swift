import RunsnextClient
import RunsnextDesign
import SwiftUI

/// Drag-to-reorder sheet for watched repositories on iPhone. Uses native edit-mode drag handles
/// so whole repository sections can be reordered in one gesture and synced across Mac and iPhone.
struct ReorderProjectsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var cards: [MergedRepoCardModel] {
        WorkspacePresentation.build(
            projects: store.projects,
            builds: store.repositories.flatMap(\.builds),
            armedBuildIDs: store.armedBuildIDs,
            productionBranches: store.preferences.effectiveProductionBranches
        ).repoCards
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(cards) { card in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(card.title)
                                .font(RunType.rowTitle)
                                .foregroundStyle(Palette.text)
                            Text(card.providersLabel)
                                .font(RunType.sectionSubtitle)
                                .foregroundStyle(Palette.textMuted)
                            Spacer(minLength: 0)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .onMove { source, destination in
                        var updated = cards
                        updated.move(fromOffsets: source, toOffset: destination)
                        Task { await store.reorderProjects(updated) }
                    }
                } footer: {
                    Text(RunCopy.reorderProjectsHelp)
                        .foregroundStyle(Color.secondaryText)
                }
            }
            .environment(\.editMode, .constant(.active))
            .listStyle(.insetGrouped)
            .navigationTitle(RunCopy.reorderProjects)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(RunCopy.done) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
