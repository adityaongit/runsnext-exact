import RunsnextClient
import SwiftUI

struct ActivityView: View {
    @Environment(AppStore.self) private var store
    @State private var loadingMore = false

    private var days: [Date] {
        Set(store.activity.map { Calendar.current.startOfDay(for: $0.occurredAt) }).sorted(by: >)
    }

    var body: some View {
        List {
            if store.isOffline || store.configuration.isDemo {
                Section {
                    if store.isOffline { FreshnessView(date: store.updatedAt, offline: true) }
                    if store.configuration.isDemo { Text("Sample activity").font(.subheadline).foregroundStyle(Color.secondaryText) }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            if store.activity.isEmpty {
                ContentUnavailableView("No activity yet", systemImage: "waveform.path", description: Text("Build starts, results, and approvals will appear here after your first sync."))
            }
            ForEach(days, id: \.self) { day in
                Section {
                    ForEach(events(on: day)) { event in
                        NavigationLink(value: AppRoute.build(event.buildId)) {
                            ActivityRow(event: event)
                        }
                    }
                } header: {
                    dayLabel(day).foregroundStyle(Color.secondaryText)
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

    private func events(on day: Date) -> [ActivityEvent] {
        store.activity.filter { Calendar.current.isDate($0.occurredAt, inSameDayAs: day) }.sorted {
            $0.occurredAt == $1.occurredAt ? $0.id < $1.id : $0.occurredAt > $1.occurredAt
        }
    }

    private func dayLabel(_ day: Date) -> Text {
        if Calendar.current.isDateInToday(day) { return Text("Today") }
        if Calendar.current.isDateInYesterday(day) { return Text("Yesterday") }
        return Text(day, format: .dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

private struct ActivityRow: View {
    let event: ActivityEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(event.projectName).font(.headline).fixedSize(horizontal: false, vertical: true)
            Label(event.branch, systemImage: "arrow.triangle.branch")
                .font(.subheadline).foregroundStyle(Color.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    StatusLabel(status: event.status, compact: true)
                    Spacer(minLength: 8)
                    timestamp
                }
                VStack(alignment: .leading, spacing: 4) {
                    StatusLabel(status: event.status, compact: true)
                    timestamp
                }
            }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .accessibilityElement(children: .combine)
    }

    private var timestamp: some View {
        Text(event.occurredAt, format: .dateTime.hour().minute())
            .font(.caption.monospacedDigit()).foregroundStyle(Color.secondaryText)
    }
}

#if DEBUG
#Preview("Activity") {
    NavigationStack { ActivityView() }.environment(AppStore.preview()).preferredColorScheme(.dark)
}
#endif
