import AppIntents
import SwiftUI
import WidgetKit
import ActivityKit

struct RepositoryEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Repository")
    static let defaultQuery = RepositoryQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct RepositoryQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [RepositoryEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }
    func suggestedEntities() async throws -> [RepositoryEntity] {
        var seen: Set<String> = []
        return SharedSnapshots.readForCurrentAccount().builds.compactMap { build in
            guard seen.insert(build.repositoryID).inserted else { return nil }
            return RepositoryEntity(id: build.repositoryID, name: build.projectName)
        }
    }
}

struct RepositoryIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Builds to show"
    static let description = IntentDescription("Show all watched projects or choose one repository.")
    @Parameter(title: "Repository") var repository: RepositoryEntity?
}

struct BuildEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let repositoryID: String?
    var builds: [WidgetBuild] { snapshot.builds.filter { repositoryID == nil || $0.repositoryID == repositoryID } }
}

struct BuildTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BuildEntry {
        .init(date: .now, snapshot: .init(updatedAt: .now, builds: [.init(id: "preview", repositoryID: "preview", projectName: "runsnext", branch: "main", status: "running")]), repositoryID: nil)
    }
    func snapshot(for configuration: RepositoryIntent, in context: Context) async -> BuildEntry {
        .init(date: .now, snapshot: SharedSnapshots.readForCurrentAccount(), repositoryID: configuration.repository?.id)
    }
    func timeline(for configuration: RepositoryIntent, in context: Context) async -> Timeline<BuildEntry> {
        let fetched = await WidgetFetcher.fetch()
        let snapshot = WidgetCredentialStore.read() == nil ? .empty : (fetched ?? SharedSnapshots.readForCurrentAccount())
        let entry = BuildEntry(date: .now, snapshot: snapshot, repositoryID: configuration.repository?.id)
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900)))
    }
}


struct BuildWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BuildEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Builds", systemImage: "square.stack.3d.up.fill").font(.headline)
                Spacer()
            }
            if entry.builds.isEmpty {
                Text("Choose projects in runsnext").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(Array(entry.builds.prefix(family == .systemSmall ? 1 : 3))) { build in
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: BuildStatusPresentation(status: build.status, style: .widget).symbol).foregroundStyle(BuildStatusPresentation(status: build.status, style: .widget).color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(build.projectName).font(.callout.weight(.medium)).lineLimit(1)
                            Text(build.branch).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if family != .systemSmall { Text(BuildStatusPresentation(status: build.status, style: .widget).title).font(.caption).foregroundStyle(BuildStatusPresentation(status: build.status, style: .widget).color) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Spacer(minLength: 0)
            if entry.snapshot.updatedAt != .distantPast {
                HStack(spacing: 4) { Text("Synced"); Text(entry.snapshot.updatedAt, style: .relative); Text("ago") }
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(entry.builds.first.map { SafeLink.build($0.id) } ?? URL(string: "buildnotifier://builds"))
    }
}

struct BuildsWidget: Widget {
    let kind = "BuildsWidget"
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: RepositoryIntent.self, provider: BuildTimelineProvider()) { entry in
            BuildWidgetView(entry: entry)
        }
        .configurationDisplayName("Build status")
        .description("Keep your watched projects close.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BuildLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BuildActivityAttributes.self) { context in
            HStack(spacing: 16) {
                Image(systemName: BuildStatusPresentation(status: context.state.status, style: .widget).symbol)
                    .font(.title).foregroundStyle(BuildStatusPresentation(status: context.state.status, style: .widget).color)
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.state.projectName).font(.headline)
                    Text(context.state.branch).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Text(context.isStale ? "Waiting for an update" : BuildStatusPresentation(status: context.state.status, style: .widget).title)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            .activityBackgroundTint(Color(uiColor: .secondarySystemBackground))
            .widgetURL(SafeLink.build(context.attributes.buildId))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.projectName, systemImage: "square.stack.3d.up.fill").font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: BuildStatusPresentation(status: context.state.status, style: .widget).symbol).foregroundStyle(BuildStatusPresentation(status: context.state.status, style: .widget).color)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.branch).lineLimit(1)
                        Spacer()
                        Text(context.isStale ? "Updating…" : BuildStatusPresentation(status: context.state.status, style: .widget).title).foregroundStyle(BuildStatusPresentation(status: context.state.status, style: .widget).color)
                    }.font(.caption)
                }
            } compactLeading: {
                Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.blue)
            } compactTrailing: {
                Image(systemName: BuildStatusPresentation(status: context.state.status, style: .widget).symbol).foregroundStyle(BuildStatusPresentation(status: context.state.status, style: .widget).color)
            } minimal: {
                Image(systemName: BuildStatusPresentation(status: context.state.status, style: .widget).symbol).foregroundStyle(BuildStatusPresentation(status: context.state.status, style: .widget).color)
            }
            .widgetURL(SafeLink.build(context.attributes.buildId))
            .keylineTint(.blue)
        }
    }
}

@main
struct BuildNotifierWidgetBundle: WidgetBundle {
    var body: some Widget { BuildsWidget(); BuildLiveActivity() }
}
