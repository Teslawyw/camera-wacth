import Foundation
import SwiftUI
import CameraWacthCore

@MainActor
final class IOSModel: ObservableObject {
    @Published var state: AppState {
        didSet { try? store.save(state) }
    }
    let store: AppStore

    init(store: AppStore = AppStore()) {
        self.store = store
        self.state = store.load() ?? AppState.seeded()
    }

    var project: Project? { state.activeProject }

    var masterSnapshot: CameraSnapshot? { project?.masterSnapshot }

    var latestReport: WatchReport? { project?.latestReport }

    func createManualReport() {
        guard let index = state.activeProjectIndex else { return }
        let project = state.projects[index]
        let snapshots = project.sortedSpecs.compactMap { project.snapshots[$0.channel] }
        guard !snapshots.isEmpty else { return }
        let draft = ReportComposer.localDraft(
            project: project,
            events: [],
            snapshots: snapshots,
            granularity: .medium
        )
        let report = WatchReport(
            projectID: project.id,
            granularity: .medium,
            provider: .localFallback,
            status: .ready,
            title: draft.title,
            executiveSummary: draft.executiveSummary,
            findings: draft.findings,
            recommendations: draft.recommendations,
            evidenceSnapshots: snapshots,
            errorMessage: "iOS 配套端 0.0.0 只生成本地简报；检测后 DeepSeek 汇报与 Mac 端同步在后续迭代接入。"
        )
        state.projects[index].reports.append(report)
        state.projects[index].updatedAt = Date()
    }

    func setRuleEnabled(_ id: UUID, enabled: Bool) {
        guard let index = state.activeProjectIndex,
              let ruleIndex = state.projects[index].rules.firstIndex(where: { $0.id == id })
        else { return }
        state.projects[index].rules[ruleIndex].enabled = enabled
    }

    func deleteProject(_ id: UUID) {
        guard state.projects.count > 1 else { return }
        state.projects.removeAll { $0.id == id }
        if state.activeProjectID == id { state.activeProjectID = state.projects.first?.id }
    }
}
