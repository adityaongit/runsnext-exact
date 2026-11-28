import RunsnextClient
import RunsnextDesign
import SwiftUI

/// The branches whose build-and-deploy runs are production. Same words and checks as the Mac's section.
struct ProductionBranchesSection: View {
    @Environment(AppStore.self) private var store
    @State private var text = ""
    @State private var serverError: String?
    @State private var saving = false

    private var saved: [String] { store.preferences.effectiveProductionBranches }
    private var isSupported: Bool { store.supportsProductionBranches }
    private var patterns: [String] { ProductionBranches.parse(text) }
    private var hasChanges: Bool { patterns != saved }
    private var problem: String? {
        hasChanges ? ProductionBranches.problem(in: patterns).map(RunCopy.productionBranchProblem) : nil
    }
    private var canSave: Bool { isSupported && hasChanges && problem == nil && !saving }

    var body: some View {
        Section {
            HStack {
                TextField(RunCopy.productionBranches, text: $text, prompt: Text(RunCopy.productionBranchesPlaceholder))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(save)
                    .accessibilityLabel(RunCopy.productionBranches)
                Button(RunCopy.saveProductionBranches, action: save)
                    .disabled(!canSave)
            }
            if let message = problem ?? serverError { FieldProblem(message) }
            if saving { ProgressView(RunCopy.savingProductionBranches) }
        } header: {
            Text(RunCopy.deploysSection).foregroundStyle(Color.secondaryText)
        } footer: {
            Text(isSupported ? RunCopy.productionBranchesHelp : RunCopy.productionBranchesUnsupported)
        }
        .disabled(!isSupported || saving)
        .onAppear { text = ProductionBranches.text(saved) }
        .onChange(of: text) { serverError = nil }
        .onChange(of: saved) { previous, current in
            if ProductionBranches.parse(text) == previous { text = ProductionBranches.text(current) }
        }
    }

    private func save() {
        guard canSave else { return }
        let patterns = patterns
        saving = true
        Task {
            defer { saving = false }
            do {
                try await store.saveProductionBranches(patterns)
                text = ProductionBranches.text(patterns)
            } catch { serverError = error.localizedDescription }
        }
    }
}
