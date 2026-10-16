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
        .init(date: .now, snapshot: .init(updatedAt: .now, builds: [.init(id: "preview", repositoryID: "preview", projectName: "Build Notifier", branch: "main", status: "running")]), repositoryID: nil)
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

private enum WidgetFetcher {
    // The extension receives only a revocable summary-reading token, never an account session.
    static func fetch() async -> WidgetSnapshot? {
        guard let credentials = WidgetCredentialStore.read(), credentials.apiOrigin.scheme == "https" else { return nil }
        var request = URLRequest(url: credentials.apiOrigin.appendingPathComponent("v1/widgets/summary"))
        request.setValue("Bearer \(credentials.token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard WidgetCredentialStore.read()?.token == credentials.token else { return nil }
            guard let response = response as? HTTPURLResponse else { return nil }
            if response.statusCode == 401 || response.statusCode == 403 {
                WidgetCredentialStore.clear()
                SharedSnapshots.clear()
                return .empty
            }
            guard response.statusCode == 200 else { return nil }
            struct Response: Decodable {
                struct Repository: Decodable {
                    struct Build: Decodable { let id: String; let projectName: String; let branch: String; let status: String }
                    let id: String
                    let builds: [Build]
                }
                let items: [Repository]
                let updatedAt: String
            }
            let payload = try JSONDecoder().decode(Response.self, from: data)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let fractional = formatter.date(from: payload.updatedAt)
            formatter.formatOptions = [.withInternetDateTime]
            guard let date = fractional ?? formatter.date(from: payload.updatedAt) else { return nil }
            let snapshot = WidgetSnapshot(updatedAt: date, builds: payload.items.flatMap { repository in
                repository.builds.map { WidgetBuild(id: $0.id, repositoryID: repository.id, projectName: $0.projectName, branch: $0.branch, status: $0.status) }
            }, credentialFingerprint: credentials.fingerprint)
            // A sign out may have happened while the request was in flight.
            guard WidgetCredentialStore.read()?.token == credentials.token else { return nil }
            SharedSnapshots.save(snapshot)
            return snapshot
        } catch { return nil }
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
                Text("Choose projects in Build Notifier").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(Array(entry.builds.prefix(family == .systemSmall ? 1 : 3))) { build in
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: WidgetStatus.symbol(build.status)).foregroundStyle(WidgetStatus.color(build.status))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(build.projectName).font(.callout.weight(.medium)).lineLimit(1)
                            Text(build.branch).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if family != .systemSmall { Text(WidgetStatus.title(build.status)).font(.caption).foregroundStyle(WidgetStatus.color(build.status)) }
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
        .widgetURL(entry.builds.first.map { deepLink($0.id) } ?? URL(string: "buildnotifier://builds"))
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
                Image(systemName: WidgetStatus.symbol(context.state.status))
                    .font(.title).foregroundStyle(WidgetStatus.color(context.state.status))
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.state.projectName).font(.headline)
                    Text(context.state.branch).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Text(context.isStale ? "Waiting for an update" : WidgetStatus.title(context.state.status))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            .activityBackgroundTint(Color(uiColor: .secondarySystemBackground))
            .widgetURL(deepLink(context.attributes.buildId))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.projectName, systemImage: "square.stack.3d.up.fill").font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: WidgetStatus.symbol(context.state.status)).foregroundStyle(WidgetStatus.color(context.state.status))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.branch).lineLimit(1)
                        Spacer()
                        Text(context.isStale ? "Updating…" : WidgetStatus.title(context.state.status)).foregroundStyle(WidgetStatus.color(context.state.status))
                    }.font(.caption)
                }
            } compactLeading: {
                Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.blue)
            } compactTrailing: {
                Image(systemName: WidgetStatus.symbol(context.state.status)).foregroundStyle(WidgetStatus.color(context.state.status))
            } minimal: {
                Image(systemName: WidgetStatus.symbol(context.state.status)).foregroundStyle(WidgetStatus.color(context.state.status))
            }
            .widgetURL(deepLink(context.attributes.buildId))
            .keylineTint(.blue)
        }
    }
}

private enum WidgetStatus {
    static func symbol(_ status: String) -> String {
        switch status {
        case "success": "checkmark.circle.fill"
        case "failed": "xmark.circle.fill"
        case "approval": "hand.raised.fill"
        case "running": "arrow.trianglehead.2.clockwise.rotate.90"
        case "queued": "clock"
        case "canceled": "minus.circle"
        default: "questionmark.circle"
        }
    }
    static func color(_ status: String) -> Color {
        switch status { case "success": .green; case "failed": .red; case "approval": .orange; case "running", "queued": .blue; default: .secondary }
    }
    static func title(_ status: String) -> String { status == "approval" ? "Needs approval" : status.capitalized }
}

private func deepLink(_ id: String) -> URL {
    var components = URLComponents()
    components.scheme = "buildnotifier"
    components.host = "build"
    components.queryItems = [.init(name: "id", value: id)]
    return components.url!
}

@main
struct BuildNotifierWidgetBundle: WidgetBundle {
    var body: some Widget { BuildsWidget(); BuildLiveActivity() }
}
