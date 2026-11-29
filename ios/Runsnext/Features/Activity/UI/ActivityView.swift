import RunsnextClient
import RunsnextDesign
import SwiftUI

/// What changed, newest first and grouped by day, in the dashboard's row density.
struct ActivityView: View {
    @Environment(AppStore.self) private var store
    @State private var loadingMore = false


    var body: some View {
        List {
            if store.isOffline || store.configuration.isDemo {
                Section {
                    if store.isOffline { FreshnessView(date: store.updatedAt, offline: true) }
                    if store.configuration.isDemo { Text("Sample activity").font(RunType.rowMeta).foregroundStyle(Palette.textMuted) }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .runSectionInsets()
            }
            if store.activity.isEmpty {
                ContentUnavailableView("No activity yet", systemImage: "waveform.path", description: Text("Build starts, results, and approvals will appear here after your first sync."))
            }
            ForEach(ActivityDay.group(store.activity)) { day in
                Section {
                    ForEach(day.events) { event in
                        NavigationLink(value: AppRoute.build(event.buildId)) {
                            ActivityEventRow(event: event)
                        }
                        .runRowInsets()
                    }
                } header: {
                    Text(RunCopy.dayTitle(day.day)).runSectionInsets()
                }
            }
            if store.nextActivityCursor != nil {
                Section {
                    Button {
                        loadingMore = true
                        Task { await store.loadMoreActivity(); loadingMore = false }
                    } label: {
                        HStack {
                            Text(loadingMore ? "Loading earlier activity…" : "Load earlier activity")
                                .font(RunType.rowBody)
                            Spacer()
                            if loadingMore { ProgressView() }
                        }
                    }
                    .disabled(loadingMore)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.large)
        .task { await store.loadActivity() }
        .refreshable { await store.loadActivity() }
    }

}

#if DEBUG
#Preview("Activity") {
    NavigationStack { ActivityView() }.environment(AppStore.preview()).preferredColorScheme(.dark)
}
#endif
