import SwiftUI

struct ActivityView: View {
    @Environment(AppStore.self) private var store
    @State private var loadingMore = false
    private var days: [Date] {
        Set(store.activity.map { Calendar.current.startOfDay(for: $0.occurredAt) }).sorted(by: >)
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("The story of your releases.").font(.title2.weight(.bold)).tracking(-0.6)
                    Text("Status changes across your watched projects.").font(.subheadline).foregroundStyle(.secondary)
                }.padding(.top, 8)
                if store.configuration.isDemo { Label("Sample activity", systemImage: "sparkles").font(.caption).foregroundStyle(RunTheme.accent) }
                if store.isOffline { FreshnessView(date: store.updatedAt, offline: true) }
                if store.activity.isEmpty {
                    ContentUnavailableView("All quiet for now", systemImage: "waveform.path", description: Text("New build starts, results, and approvals appear here after your first sync."))
                }
                ForEach(days, id: \.self) { day in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(day, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                            .font(.caption.weight(.bold)).textCase(.uppercase).tracking(1).foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(events(on: day)) { event in
                                NavigationLink(value: AppRoute.build(event.buildId)) {
                                    HStack(alignment: .top, spacing: 14) {
                                        VStack(spacing: 0) {
                                            Circle().fill(RunTheme.accent).frame(width: 8, height: 8).padding(.top, 6)
                                            Rectangle().fill(RunTheme.accent.opacity(0.18)).frame(width: 1).frame(minHeight: 60)
                                        }.accessibilityHidden(true)
                                        VStack(alignment: .leading, spacing: 7) {
                                            HStack(alignment: .firstTextBaseline) {
                                                Text(event.projectName).font(.headline).foregroundStyle(.primary)
                                                Spacer()
                                                Text(event.occurredAt, format: .dateTime.hour().minute()).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                            }
                                            Text(event.branch).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                            StatusLabel(status: event.status, compact: true)
                                        }.padding(.bottom, 24)
                                    }.contentShape(.rect).accessibilityElement(children: .combine)
                                }.buttonStyle(.plain)
                            }
                        }.padding(18).padding(.bottom, -18).background(RunTheme.surface, in: .rect(cornerRadius: 24))
                    }
                }
                if store.nextActivityCursor != nil {
                    Button {
                        Task { loadingMore = true; await store.loadMoreActivity(); loadingMore = false }
                    } label: {
                        HStack { if loadingMore { ProgressView() }; Text(loadingMore ? "Loading…" : "Load earlier activity") }.frame(maxWidth: .infinity).padding(12)
                    }.buttonStyle(.bordered).disabled(loadingMore)
                }
            }.padding(20).padding(.bottom, 24)
        }
        .background(RunTheme.canvas)
        .navigationTitle("Activity").navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
    }
    private func events(on day: Date) -> [ActivityEvent] {
        store.activity.filter { Calendar.current.isDate($0.occurredAt, inSameDayAs: day) }.sorted { $0.occurredAt > $1.occurredAt }
    }
}

#Preview("Activity") { NavigationStack { ActivityView() }.environment(AppStore.preview()).preferredColorScheme(.dark) }
