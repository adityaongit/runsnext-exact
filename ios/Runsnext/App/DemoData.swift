import RunsnextClient
#if DEBUG
import UIKit

extension AppStore {
    func installDemoFixtures(scenario: DemoDataScenario? = nil) {
        guard configuration.isDemo else { return }
        let selected = scenario ?? configuration.demoDataScenario
        let dataset = DemoData.dataset(selected)
        demoDataScenario = selected
        isSignedIn = true
        isStarting = false
        repositories = dataset.repositories
        activity = dataset.activity
        projects = dataset.projects
        connections = dataset.connections
        if preferences.productionBranches == nil { preferences.productionBranches = ProductionBranches.defaults }
        nextActivityCursor = nil
        updatedAt = selected == .empty ? nil : .now
        isOffline = false
        didLoadSettings = true
        notificationPermission = .authorized
        notificationRegistration = .registered

        // Stay on the current screen when its item exists in the new fixture.
        if scenario != nil {
            dashboardPath = validDemoPath(dashboardPath)
            activityPath = validDemoPath(activityPath)
            settingsPath = validDemoPath(settingsPath)
            return
        }
        guard let screen = configuration.screenshotScreen else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        switch screen {
        case "activity": selectedTab = 1
        case "settings", "connections", "notifications", "connect-circleci", "connect-vercel": selectedTab = 2
        case "onboarding": isSettingUp = true
        case "project-detail": dashboardPath = [.project(demoProjectID)]
        case "build-detail": dashboardPath = [.build(demoBuildID)]
        case "manage-projects": dashboardPath = [.manageProjects]
        default: break
        }
    }

    /// The screenshot routes' project and run, from whichever fixture is installed.
    private var demoProjectID: String {
        projects.first { $0.id == "circleci:api" }?.id ?? projects.first { $0.isWatched }?.id ?? ""
    }

    private var demoBuildID: String {
        let builds = repositories.flatMap(\.builds)
        return builds.first { $0.id == "circleci:demo-approval" }?.id
            ?? builds.first { $0.normalizedStatus.isPending }?.id ?? builds.first?.id ?? ""
    }

    private func validDemoPath(_ path: [AppRoute]) -> [AppRoute] {
        let projectIDs = Set(projects.map(\.id))
        let buildIDs = Set(repositories.flatMap(\.builds).map(\.id))
        return path.filter { route in
            switch route {
            case .project(let id): projectIDs.contains(id)
            case .build(let id): buildIDs.contains(id)
            case .manageProjects: true
            }
        }
    }
}
#endif
