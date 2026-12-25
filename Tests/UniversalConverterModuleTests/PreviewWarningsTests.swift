import Foundation
import Testing
@testable import UniversalConverterModule

@Test func sharedWarningsAreShownOnceAndSpecificOnesStayWithTheirItem() {
    func item(_ warnings: [String]) -> ConversionPlanItem {
        ConversionPlanItem(sources: [], operation: .convert, targetFormat: .mp3, executionKind: .ffmpeg,
                           destinationRelativePath: "a.mp3", estimatedOutputBytes: nil, warnings: warnings)
    }
    func plan(_ items: [ConversionPlanItem], _ warnings: [String]) -> ConversionPlan {
        ConversionPlan(revision: 1, items: items, outputFolder: URL(fileURLWithPath: "/tmp"), options: .init(),
                       warnings: warnings, estimatedOutputBytes: nil, containsArchiveEntries: false)
    }
    let small = plan([item(["común", "propio"]), item(["común"])], ["común", "general", "propio"])
    #expect(small.sharedWarnings == ["común", "general"])

    // Un aviso de un elemento que la lista no llega a mostrar no se pierde.
    let many = (0..<ConversionPlan.previewItemLimit).map { _ in item([]) } + [item(["oculto"])]
    #expect(plan(many, ["oculto"]).sharedWarnings == ["oculto"])
    #expect(ConverterExecutionKind.copy.displayName == "Copia directa")
}
