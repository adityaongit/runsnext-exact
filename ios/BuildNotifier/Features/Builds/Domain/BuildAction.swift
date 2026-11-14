import Foundation

enum WorkflowAction: Equatable {
    case approve(String)
    case retry
    case cancel

    var name: String {
        switch self {
        case .approve: "approve"
        case .retry: "retry"
        case .cancel: "cancel"
        }
    }

    var approvalRequestID: String? {
        if case .approve(let id) = self { return id }
        return nil
    }
}

struct WorkflowActionRequest: Identifiable {
    let id: String
    let buildID: String
    let action: WorkflowAction

    init(buildID: String, action: WorkflowAction, id: String = UUID().uuidString) {
        self.id = id
        self.buildID = buildID
        self.action = action
    }

    var title: String { action.name.capitalized }
    var body: [String: Any] {
        var body: [String: Any] = ["action": action.name]
        if let approvalRequestID = action.approvalRequestID { body["approvalRequestId"] = approvalRequestID }
        return body
    }
}

struct PipelineRequest: Identifiable {
    let id: String
    let projectID: String
    let branch: String
    let environment: String

    init(projectID: String, branch: String, environment: String, id: String = UUID().uuidString) {
        self.id = id
        self.projectID = projectID
        self.branch = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        self.environment = environment.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: [String: Any] {
        var body: [String: Any] = ["branch": branch]
        if !environment.isEmpty { body["environment"] = environment }
        return body
    }
}

extension ActionResponse {
    func requireSuccess() throws {
        switch status {
        case "uncertain":
            throw APIError(code: "action_uncertain", message: "The provider has not confirmed this request. Refresh build status before retrying. Retry uses the original request ID.", status: 202)
        case "failed":
            throw APIError(code: "action_failed", message: "The provider rejected this request. Check the project permissions, branch, and environment before trying a new request.", status: 422)
        default: break
        }
    }
}
