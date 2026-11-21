import RunsnextClient
import Foundation

enum AppRoute: Hashable {
    case project(String)
    case build(String)
    case manageProjects
}
