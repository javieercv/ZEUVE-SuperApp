import Foundation
import ZEUVECore

public struct GlobalHistoryEntry: Sendable, Equatable, Identifiable {
    public let record: OperationHistoryRecord
    public let moduleName: String
    public let moduleIcon: String
    public let presentation: ModuleHistoryPresentation
    public var id: UUID { record.id }
}

public final class GlobalHistoryService: @unchecked Sendable {
    private let repository: HistoryRepository
    public init(repository: HistoryRepository) { self.repository = repository }

    public func entries(
        manifests: [ModuleManifest],
        presenters: [any ModuleHistoryPresenter],
        moduleID: String? = nil,
        limit: Int = 500
    ) throws -> [GlobalHistoryEntry] {
        let manifestByID = Dictionary(uniqueKeysWithValues: manifests.map { ($0.identifier, $0) })
        let presenterByID = Dictionary(uniqueKeysWithValues: presenters.map { ($0.moduleID, $0) })
        let records = try repository.summaries(moduleID: moduleID, limit: limit) { record in
            let presenter = presenterByID[record.moduleID] ?? GenericModuleHistoryPresenter(moduleID: record.moduleID)
            if let value = (presenter as? any ModuleHistorySummaryPresenter)?.summary(for: record) { return value }
            let value = presenter.presentation(for: record)
            return OperationHistorySummary(title: value.title, subtitle: value.subtitle,
                                           details: value.details, outputFolder: value.outputFolder,
                                           outcome: value.outcome)
        }
        return records.compactMap { record in
            let manifest = manifestByID[record.moduleID]
            guard let summary = record.summary else { return nil }
            return GlobalHistoryEntry(
                record: record,
                moduleName: manifest?.name ?? record.moduleID,
                moduleIcon: manifest?.presentation.systemImage ?? "puzzlepiece.extension",
                presentation: ModuleHistoryPresentation(title: summary.title, subtitle: summary.subtitle,
                                                        details: summary.details, outputFolder: summary.outputFolder,
                                                        outcome: summary.outcome)
            )
        }
    }
}
