import Foundation
import XCTest
@testable import OrganizerModule

final class OrganizerPlannerTests: OrganizerTestCase {
    func testRecursiveCaseCollisionsRespectVolumeAndEveryPolicy() throws {
        try write("a/Foto.jpg")
        try write("b/foto.jpg")
        for sensitive in [false, true] {
            for policy in ConflictPolicy.allCases {
                let plan = try OrganizerPlanner(caseSensitiveNames: { _ in sensitive }).buildPlan(
                    folder: root, options: .init(recursive: true, conflictPolicy: policy)
                )
                let skipped = !sensitive && policy == .skip
                XCTAssertEqual(plan.operations.count, skipped ? 1 : 2, "\(sensitive) \(policy)")
                XCTAssertEqual(plan.operations.filter(\.conflict).count, !sensitive && !skipped ? 1 : 0)
                XCTAssertEqual(plan.ignored.count, skipped ? 1 : 0)
                if !sensitive && !skipped {
                    XCTAssertTrue(plan.operations.contains { $0.destination.lastPathComponent.contains("_2") })
                }
            }
        }
    }

    func testNewFoldersUseVolumeComparisonAndSelectionSnapshot() throws {
        try write("a.one")
        try write("b.two")
        let rules: [String: ExtensionRule] = [
            "one": .init(category: "Modelos", formatFolder: "A"),
            "two": .init(category: "modelos", formatFolder: "a"),
        ]
        for sensitive in [false, true] {
            let plan = try OrganizerPlanner(caseSensitiveNames: { _ in sensitive }).buildPlan(
                folder: root, options: .init(keepRelated: false, customRules: rules)
            )
            XCTAssertEqual(plan.summary().foldersToCreate, sensitive ? 4 : 2)
            let first = try XCTUnwrap(plan.operations.first)
            XCTAssertEqual(plan.summary(selectedIDs: [first.id]).foldersToCreate, 2)
        }
    }

    func testSummaryNeverConsultsDiskAndPlanDecodesLegacyData() throws {
        try write("a.pdf")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        let spy = SummaryFileManager()
        let summary = plan.summary(fileManager: spy)
        XCTAssertEqual(spy.lookups, 0)
        XCTAssertEqual(summary.foldersToCreate, 2)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Documentos/PDF"), withIntermediateDirectories: true)
        XCTAssertEqual(plan.summary(fileManager: spy), summary, "El resumen conserva la instantánea del análisis")
        XCTAssertEqual(spy.lookups, 0)
        let data = try JSONEncoder().encode(plan)
        XCTAssertEqual(try JSONDecoder().decode(OrganizerPlan.self, from: data), plan)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "directorySnapshot")
        let decoded = try JSONDecoder().decode(OrganizerPlan.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertEqual(decoded.operations, plan.operations)
        XCTAssertEqual(decoded.summary(fileManager: spy).foldersToCreate, 0)
        XCTAssertEqual(spy.lookups, 0)
    }

    func testProtectedPersonalLocationsAndCloudExceptionsUseCanonicalComponents() throws {
        let home = root.appendingPathComponent("Home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let planner = OrganizerPlanner(homeDirectory: home)
        for path in ["/", "/Users", "/uSeRs/Someone", "/Users/Shared/../Other", "/System", "/system/Library", "/Library", "/Applications", "/usr/bin", "/private/zeuve-protected-location"] {
            XCTAssertTrue(planner.isUnsafeLocation(URL(fileURLWithPath: path)), path)
        }
        for relative in ["", "Library", "Library/Preferences", "library/Caches/test", "Library/CloudStorage", "Library/Mobile Documents", "Library/Mobile Documents/other"] {
            let folder = home.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            XCTAssertTrue(planner.isUnsafeLocation(folder), relative)
            XCTAssertThrowsError(try planner.validate(folder)) { error in
                guard case OrganizerError.unsafeSystemLocation = error else { return XCTFail("Error inesperado: \(error)") }
            }
        }
        for relative in ["Downloads", "Documents", "Desktop", "Other", "Library2", "Library/Mobile Documents/com~apple~CloudDocs", "Library/Mobile Documents/com~apple~CloudDocs/Documents", "Library/CloudStorage/Provider", "Library/CloudStorage/Provider/Documents"] {
            let folder = home.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            XCTAssertFalse(planner.isUnsafeLocation(folder), relative)
            XCTAssertNoThrow(try planner.validate(folder), relative)
        }
        for path in ["/Users/Shared", "/Users/Other/Documents", "/Users/x/Library2", "/Volumes/External/Documents", "/Users2"] {
            XCTAssertFalse(planner.isUnsafeLocation(URL(fileURLWithPath: path)), path)
        }
        let link = root.appendingPathComponent("Alias")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: home)
        XCTAssertThrowsError(try planner.validate(link)) { error in
            guard case OrganizerError.unsafeSystemLocation = error else { return XCTFail("Error inesperado: \(error)") }
        }
        let libraryLink = root.appendingPathComponent("LibraryAlias")
        try FileManager.default.createSymbolicLink(at: libraryLink, withDestinationURL: home.appendingPathComponent("Library"))
        XCTAssertThrowsError(try planner.validate(libraryLink))
    }

    func testUnreadableSubfolderIsSkippedAndTheRestIsPlanned() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("organizer-unreadable-\(UUID())")
        let locked = root.appendingPathComponent("privada")
        try manager.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: root.appendingPathComponent("foto.jpg"))
        try manager.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer {
            try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? manager.removeItem(at: root)
        }
        var options = OrganizerOptions()
        options.recursive = true
        let plan = try OrganizerPlanner().buildPlan(folder: root, options: options)
        XCTAssertEqual(plan.operations.map { $0.source.lastPathComponent }, ["foto.jpg"])
        XCTAssertEqual(plan.ignored.map(\.reason), [OrganizerPlanner.unreadableFolderReason])
        XCTAssertEqual(plan.ignored.first?.url.lastPathComponent, "privada")
        XCTAssertThrowsError(try OrganizerPlanner().buildPlan(folder: locked, options: options))
    }

    func testDetailedClassification() throws {
        try write("foto.png")
        try write("retrato.jpg")
        try write("clip.mp4")
        try write("manual.pdf")
        let destinations = relativeDestinations(try OrganizerPlanner().buildPlan(folder: root))
        XCTAssertTrue(destinations.contains("Imágenes/PNG/foto.png"))
        XCTAssertTrue(destinations.contains("Imágenes/JPG-JPEG/retrato.jpg"))
        XCTAssertTrue(destinations.contains("Vídeos/MP4/clip.mp4"))
        XCTAssertTrue(destinations.contains("Documentos/PDF/manual.pdf"))
    }

    func testSimpleModeUsesGeneralCategories() throws {
        try write("foto.png")
        try write("manual.pdf")
        let plan = try OrganizerPlanner().buildPlan(
            folder: root,
            options: OrganizerOptions(organizationLevel: .simple)
        )
        XCTAssertEqual(relativeDestinations(plan), ["Imágenes/foto.png", "Documentos/manual.pdf"])
    }

    func testSameStemInOneCategoryIsGrouped() throws {
        try write("proyecto.final.pdf")
        try write("proyecto.final.docx")
        let values = relativeDestinations(try OrganizerPlanner().buildPlan(folder: root))
        XCTAssertEqual(values, [
            "Documentos/proyecto.final/proyecto.final.pdf",
            "Documentos/proyecto.final/proyecto.final.docx",
        ])
    }

    func testSameStemAcrossCategoriesIsRelated() throws {
        try write("portada.pdf")
        try write("portada.png")
        let values = relativeDestinations(try OrganizerPlanner().buildPlan(folder: root))
        XCTAssertEqual(values, ["Relacionados/portada/portada.pdf", "Relacionados/portada/portada.png"])
    }

    func testRelatedGroupingCanBeDisabled() throws {
        try write("portada.pdf")
        try write("portada.png")
        let values = relativeDestinations(try OrganizerPlanner().buildPlan(
            folder: root,
            options: OrganizerOptions(keepRelated: false)
        ))
        XCTAssertEqual(values, ["Documentos/PDF/portada.pdf", "Imágenes/PNG/portada.png"])
    }

    func testEquivalentExtensionsShareFolder() throws {
        try write("uno.heic")
        try write("dos.HEIF")
        let values = relativeDestinations(try OrganizerPlanner().buildPlan(folder: root))
        XCTAssertEqual(values, ["Imágenes/HEIC-HEIF/uno.heic", "Imágenes/HEIC-HEIF/dos.HEIF"])
    }

    func testConflictsAreRenamedWithoutOverwriting() throws {
        try write("foto.jpg", contents: "new")
        try write("Imágenes/JPG-JPEG/foto.jpg", contents: "old")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        XCTAssertEqual(plan.operations.first?.destination.lastPathComponent, "foto_2.jpg")
        XCTAssertEqual(plan.operations.first?.conflict, true)
    }

    func testConflictSkipOmitsFile() throws {
        try write("foto.jpg", contents: "new")
        try write("Imágenes/JPG-JPEG/foto.jpg", contents: "old")
        let plan = try OrganizerPlanner().buildPlan(
            folder: root,
            options: OrganizerOptions(conflictPolicy: .skip)
        )
        XCTAssertTrue(plan.operations.isEmpty)
        XCTAssertTrue(plan.ignored.contains { $0.reason.contains("Conflicto") })
    }

    func testRecursiveModeIgnoresManagedFoldersAndPackages() throws {
        try write("nuevo.pdf")
        try write("Documentos/PDF/existente.pdf")
        try write("Pendiente/otro.pdf")
        try write("Demo.app/Contents/interno.pdf")
        let plan = try OrganizerPlanner().buildPlan(
            folder: root,
            options: OrganizerOptions(recursive: true)
        )
        XCTAssertEqual(Set(plan.operations.map { $0.source.lastPathComponent }), ["nuevo.pdf", "otro.pdf"])
        XCTAssertTrue(plan.ignored.contains { $0.reason == "Categoría ya organizada" })
        XCTAssertTrue(plan.ignored.contains { $0.reason == "Paquete de macOS" })
    }

    func testHiddenAndTemporaryFilesAreIgnored() throws {
        try write(".secreto.txt")
        try write("descarga.part")
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        XCTAssertTrue(plan.operations.isEmpty)
        XCTAssertEqual(Set(plan.ignored.map(\.reason)), ["Archivo oculto", "Archivo temporal"])
    }

    func testHiddenFilesCanBeIncluded() throws {
        try write(".secreto.txt")
        let plan = try OrganizerPlanner().buildPlan(
            folder: root,
            options: OrganizerOptions(includeHidden: true)
        )
        XCTAssertEqual(plan.operations.count, 1)
    }

    func testSymlinksAreNeverFollowed() throws {
        let target = try write("real.pdf")
        let link = root.appendingPathComponent("link.pdf")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let plan = try OrganizerPlanner().buildPlan(folder: root)
        XCTAssertEqual(Set(plan.operations.map { $0.source.lastPathComponent }), ["real.pdf"])
        XCTAssertTrue(plan.ignored.contains { $0.reason == "Enlace simbólico" })
    }

    func testCustomRuleAndLargeFolder() throws {
        try write("modelo.xyz")
        for index in 0..<1200 { try write("archivo_\(index).txt") }
        let options = OrganizerOptions(customRules: ["xyz": .init(category: "Modelos 3D", formatFolder: "XYZ")])
        let plan = try OrganizerPlanner().buildPlan(folder: root, options: options)
        XCTAssertEqual(plan.operations.count, 1201)
        XCTAssertTrue(relativeDestinations(plan).contains("Modelos 3D/XYZ/modelo.xyz"))
        XCTAssertEqual(plan.summary().files, 1201)
    }

    func testCustomRuleNormalizationAndSimpleDetailedDestinations() throws {
        let (ext, rule) = try OrganizerExtensionRules.normalizedRule(extension: " .XYZ ", category: " Modelos 3D ", formatFolder: " XYZ ")
        XCTAssertEqual(ext, "xyz")
        try write("modelo.xyz")
        for level in [OrganizationLevel.simple, .detailed] {
            let plan = try OrganizerPlanner().buildPlan(folder: root, options: .init(organizationLevel: level, customRules: [ext: rule]))
            XCTAssertEqual(relativeDestinations(plan), [level == .simple ? "Modelos 3D/modelo.xyz" : "Modelos 3D/XYZ/modelo.xyz"])
        }
    }

    func testUnsafeCustomRuleFailsBeforePlanningOrMovingOriginal() throws {
        let source = try write("modelo.xyz", contents: "original")
        for unsafe in ["../fuera", "..", "a/b", "a\\b", "a:b", "a\nb"] {
            XCTAssertThrowsError(try OrganizerPlanner().buildPlan(folder: root, options: .init(customRules: ["xyz": .init(category: unsafe, formatFolder: "XYZ")])))
            XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "original")
        }
    }
}

private final class SummaryFileManager: FileManager, @unchecked Sendable {
    var lookups = 0
    override func fileExists(atPath path: String) -> Bool {
        lookups += 1
        return false
    }
}
