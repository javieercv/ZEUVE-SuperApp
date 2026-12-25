import XCTest
@testable import CleanerModule
import ZEUVECore
import ZEUVEStorage
import ZEUVEOperations

private struct TestIdentityProvider: CleanerAppIdentityProviding {
    let paths: [String: String]
    let running: Set<String>
    init(paths: [String: String], running: Set<String> = []) { self.paths = paths; self.running = running }
    func identity(for url: URL) -> CleanerAppIdentity? {
        guard let bundleID = paths[url.standardizedFileURL.path] else { return nil }
        return .init(bundleID: bundleID, name: url.deletingPathExtension().lastPathComponent, path: url.standardizedFileURL.path, volumePath: "/")
    }
    func runningBundleIdentifiers() -> Set<String> { running }
    func knownApplicationURLs() -> [URL] { [] }
}

private struct TestTrashMutator: CleanerFileMutating {
    let trashRoot: URL

    func moveToTrash(_ url: URL) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: trashRoot, withIntermediateDirectories: true)
        var target = trashRoot.appendingPathComponent(url.lastPathComponent)
        if fileManager.fileExists(atPath: target.path) {
            target = trashRoot.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
        }
        try fileManager.moveItem(at: url, to: target)
        return target
    }

    func removePermanently(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }

    func restore(_ trashURL: URL, to originalURL: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: originalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.moveItem(at: trashURL, to: originalURL)
    }
}


final class CleanerModuleTests: XCTestCase {
    private func tempDirectory() throws -> URL { let u=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true);try FileManager.default.createDirectory(at:u,withIntermediateDirectories:true);return u }

    func testSharedGroupProtectionIsDeterministicInGeneralAndUninstallAnalysis() throws {
        let home = try tempDirectory(); defer { try? FileManager.default.removeItem(at: home) }
        let group = home.appendingPathComponent("Library/Group Containers/group.shared")
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        let appRoot = home.appendingPathComponent("Applications")
        let appURL = appRoot.appendingPathComponent("A.app")
        try FileManager.default.createDirectory(at: appURL, withIntermediateDirectories: true)
        let a = CleanerAppInventoryItem(identity: .init(bundleID: "test.a", name: "A", path: appURL.path, appGroups: ["group.shared", "group.shared"]))
        let service = CleanerAssociationService(homeDirectory: home, systemLibraryRoot: nil)
        for availability in [CleanerApplicationAvailability.installed, .missing, .externalVolumeUnavailable] {
            let b = CleanerAppInventoryItem(identity: .init(bundleID: "test.b", name: "B", path: appRoot.appendingPathComponent("B.app").path, appGroups: ["group.shared"]), availability: availability)
            for order in [[a, b], [b, a]] {
                for _ in 0..<25 {
                    let analyzer = CleanerUninstallAnalyzer(
                        identityProvider: TestIdentityProvider(paths: [:]), associationService: service
                    )
                    let plan = analyzer.analyze(application: a, historicalApps: order, keptPaths: [], safeSelection: true).plan
                    let candidate = try XCTUnwrap(plan.candidates.first { $0.category == .groupContainer })
                    XCTAssertEqual(candidate.associatedBundleID, "test.a")
                    XCTAssertEqual(candidate.isShared, availability != .missing)
                    XCTAssertEqual(candidate.risk, .high)
                    XCTAssertEqual(CleanerPlanner.canSelect(candidate), availability == .missing)
                    XCTAssertFalse(candidate.selected)
                    XCTAssertFalse(CleanerPlanner.selectingSafeUninstallItems(in: plan).candidates.first { $0.category == .groupContainer }!.selected)
                    if availability != .missing {
                        XCTAssertTrue(candidate.consequence.contains("Otra aplicación"))
                        XCTAssertTrue(candidate.evidences.contains { $0.explanation.contains("Otra aplicación") })
                    }
                    if availability == .externalVolumeUnavailable { XCTAssertEqual(candidate.status, .applicationUnavailable) }
                    let general = try XCTUnwrap(service.scan(installedApps: [a], historicalApps: order, keptPaths: [], runningBundleIDs: []).candidates.first)
                    XCTAssertEqual(general.associatedBundleID, "test.a")
                    XCTAssertEqual(general.isShared, availability != .missing)
                    XCTAssertEqual(general.status, availability == .externalVolumeUnavailable ? .applicationUnavailable : .notResidue)
                }
            }
        }
        let b = CleanerAppInventoryItem(identity: .init(bundleID: "test.b", name: "B", path: appRoot.appendingPathComponent("B.app").path, appGroups: ["group.shared"]))
        let runningAnalyzer = CleanerUninstallAnalyzer(identityProvider: TestIdentityProvider(paths: [:], running: ["test.b"]), associationService: service)
        let running = try XCTUnwrap(runningAnalyzer.analyze(application: a, historicalApps: [b, a], keptPaths: [], safeSelection: false).plan.candidates.first { $0.category == .groupContainer })
        XCTAssertTrue(running.applicationRunning)
        XCTAssertFalse(CleanerPlanner.canSelect(running))
        let generalRunning = try XCTUnwrap(service.scan(installedApps: [a, b], historicalApps: [b, a], keptPaths: [], runningBundleIDs: ["test.b"]).candidates.first)
        XCTAssertTrue(generalRunning.applicationRunning)

        var missingA = a; missingA.availability = .missing
        let chosenFromHistory = CleanerUninstallAnalyzer(identityProvider: TestIdentityProvider(paths: [:]), associationService: service)
        let selected = try XCTUnwrap(chosenFromHistory.analyze(application: missingA, historicalApps: [b, missingA], keptPaths: [], safeSelection: false).plan.candidates.first { $0.category == .groupContainer })
        XCTAssertTrue(selected.isShared)
        XCTAssertEqual(selected.associatedBundleID, "test.a")
        XCTAssertEqual(selected.status, .notResidue)
        for order in [[missingA, b], [b, missingA]] {
            let candidate = try XCTUnwrap(service.scan(installedApps: [b], historicalApps: order, keptPaths: [], runningBundleIDs: []).candidates.first)
            XCTAssertEqual(candidate.associatedBundleID, "test.b")
            XCTAssertEqual(candidate.status, .notResidue)
            XCTAssertFalse(candidate.isShared)
        }
    }

    func testGroupCopiesOfSameBundleAreExclusiveAndUnsignedAppsUseTheirPaths() throws {
        let home = try tempDirectory(); defer { try? FileManager.default.removeItem(at: home) }
        let group = home.appendingPathComponent("Library/Group Containers/group.test")
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        let service = CleanerAssociationService(homeDirectory: home, systemLibraryRoot: nil)
        let appURL = home.appendingPathComponent("A.app")
        try FileManager.default.createDirectory(at: appURL, withIntermediateDirectories: true)
        for bundle in ["test.same", nil] as [String?] {
            let a = CleanerAppInventoryItem(identity: .init(bundleID: bundle, name: "A", path: appURL.path, appGroups: ["group.test"]))
            let copy = CleanerAppInventoryItem(identity: .init(bundleID: bundle, name: "A", path: home.appendingPathComponent("Copy.app").path, appGroups: ["group.test"]))
            let analyzer = CleanerUninstallAnalyzer(identityProvider: TestIdentityProvider(paths: [:]), associationService: service)
            for historical in [[a], [copy, a], [a, copy]] {
                let plan = analyzer.analyze(application: a, historicalApps: historical, keptPaths: [], safeSelection: true).plan
                let candidate = try XCTUnwrap(plan.candidates.first { $0.category == .groupContainer })
                let shared = bundle == nil && historical.count > 1
                XCTAssertEqual(candidate.isShared, shared)
                XCTAssertEqual(CleanerPlanner.canSelect(candidate), !shared)
                XCTAssertFalse(candidate.selected)
                let selected = CleanerPlanner.settingUninstallSelection(true, candidateID: candidate.id, in: plan)
                XCTAssertEqual(selected.candidates.first { $0.id == candidate.id }?.selected, !shared)
            }
        }
    }

    func testManifestDeclaresMaintenancePermissionsWithoutNetwork() throws {
        let m=try CleanerModuleDefinition.manifest();XCTAssertEqual(m.identifier,cleanerModuleIdentifier);XCTAssertTrue(m.permissions.contains(.scanLocalStorage));XCTAssertTrue(m.permissions.contains(.removeLocalItems));XCTAssertFalse(m.permissions.contains(.networkAccess));XCTAssertFalse(m.permissions.contains(.executeBundledTools))
    }

    func testPersistentDataIsNeverSafePreselected() throws {
        let root=try tempDirectory();defer{try? FileManager.default.removeItem(at:root)}
        let cache=root.appendingPathComponent("cache");try Data("x".utf8).write(to:cache);let fp=CleanerFileInspection.fingerprint(at:cache)!
        let safe=CleanerCandidate(url:cache,category:.cache,evidences:[.init(strength:.strong,explanation:"test")],confidence:.high,status:.probableResidue,risk:.low,logicalSize:fp.logicalSize,allocatedSize:fp.allocatedSize,consequence:"regenerable",fingerprint:fp)
        let data=CleanerCandidate(url:cache,category:.applicationSupport,evidences:[.init(strength:.strong,explanation:"test")],confidence:.high,status:.probableResidue,risk:.high,logicalSize:fp.logicalSize,containsPotentialUserData:true,consequence:"persistente",fingerprint:fp)
        let plan=CleanerPlanner.plan(candidates:[safe,data],selectSafeItems:true);XCTAssertTrue(plan.candidates[0].selected);XCTAssertFalse(plan.candidates[1].selected)
    }

    func testPlanPlacesMarkedItemsFirstAndKeepsTheOrderAfterwards() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        func candidate(_ name: String, safe: Bool) throws -> CleanerCandidate {
            let url = root.appendingPathComponent(name); try Data("x".utf8).write(to: url)
            return CleanerCandidate(url: url, category: safe ? .cache : .applicationSupport, evidences: [.init(strength: .strong, explanation: "test")], confidence: .high, status: .probableResidue, risk: safe ? .low : .high, logicalSize: 1, containsPotentialUserData: !safe, consequence: "", fingerprint: CleanerFileInspection.fingerprint(at: url)!)
        }
        let candidates = try [candidate("datos-a", safe: false), candidate("cache-a", safe: true), candidate("datos-b", safe: false), candidate("cache-b", safe: true)]
        let plan = CleanerPlanner.plan(candidates: candidates, selectSafeItems: true)
        let names = ["cache-a", "cache-b", "datos-a", "datos-b"]
        XCTAssertEqual(plan.candidates.map(\.url.lastPathComponent), names)
        XCTAssertEqual(plan.candidates.map(\.selected), [true, true, false, false])
        let changed = CleanerPlanner.settingSelection(false, candidateID: plan.candidates[0].id, in: plan)
        XCTAssertEqual(changed.candidates.map(\.url.lastPathComponent), names)
        XCTAssertEqual(CleanerPlanner.plan(candidates: candidates, selectSafeItems: false).candidates.map(\.url.lastPathComponent), ["datos-a", "cache-a", "datos-b", "cache-b"])
    }

    func testSystemAndNestedApplicationsAreSeparatedFromInstalledOnes() {
        func isInternal(_ path: String) -> Bool { CleanerAppIdentity(bundleID: nil, name: "x", path: path).isSystemOrInternal }
        for path in ["/System/Library/CoreServices/Finder.app", "/System/Applications/Mail.app", "/Library/Apple/System/X.app",
                     "/Applications/A.app/Contents/Helpers/B.app", "/Library/Frameworks/P.framework/Versions/3/P.app", "/Applications/Safari.app"] {
            XCTAssertTrue(isInternal(path), path)
        }
        for path in ["/Applications/A.app", "/Applications/Grupo/A.app", "/Users/x/Applications/A.app", "/Volumes/Disco/A.app", "/Library/Application Support/Marca/A.app"] {
            XCTAssertFalse(isInternal(path), path)
        }
    }

    func testApplicationWithBlankDeclaredNameUsesItsFileName() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Sin nombre.app")
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": "test.blank", "CFBundleDisplayName": " ", "CFBundleName": ""]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appendingPathComponent("Contents/Info.plist"))
        XCTAssertEqual(SystemCleanerAppIdentityProvider().identity(for: app)?.name, "Sin nombre")
    }

    func testSymlinkFingerprintDoesNotFollowTarget() throws {
        let root=try tempDirectory();defer{try? FileManager.default.removeItem(at:root)};let target=root.appendingPathComponent("target");try Data(repeating:1,count:4096).write(to:target);let link=root.appendingPathComponent("link");try FileManager.default.createSymbolicLink(at:link,withDestinationURL:target);let fp=CleanerFileInspection.fingerprint(at:link);XCTAssertEqual(fp?.isSymbolicLink,true);XCTAssertNotEqual(fp?.logicalSize,4096)
    }

    func testMigrationCreatesCleanerTables() throws {
        let root=try tempDirectory();defer{try? FileManager.default.removeItem(at:root)};let db=try SQLiteDatabase(url:root.appendingPathComponent("db.sqlite"));try StorageMigrations.migrate(db);let names=try db.query("SELECT name FROM sqlite_master WHERE type='table'").compactMap{try? $0.string("name")};for name in ["cleaner_app_inventory","cleaner_associated_roots","cleaner_user_decisions","cleaner_scan_metadata","cleaner_undo_items"]{XCTAssertTrue(names.contains(name),name)}
    }

    func testMalformedInventoryRowIsReportedInsteadOfSilentlyDiscarded() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite")); let repo = try CleanerRepository(database: db)
        try db.execute(
            "INSERT INTO cleaner_app_inventory(bundle_id,path,volume_path,first_seen,last_seen,identity_blob) VALUES(?,?,?,?,?,?)",
            bindings: [.text("com.test.invalid"), .text("/Applications/Invalid.app"), .text("/"), .text("2026-09-25T00:00:00Z"), .text("2026-09-25T00:00:00Z"), .blob(Data("{".utf8))]
        )
        XCTAssertThrowsError(try repo.loadInventory()) { error in
            XCTAssertEqual(error as? SQLiteDatabaseError, .invalidColumn("identity_blob"))
        }
    }

    func testMalformedUndoRowIsReportedInsteadOfSilentlyDiscarded() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite")); let repo = try CleanerRepository(database: db)
        let historyID = UUID()
        try db.execute(
            "INSERT INTO cleaner_undo_items(id,operation_id,original_path,trash_path,fingerprint_blob,created_at) VALUES(?,?,?,?,?,?)",
            bindings: [.text("not-a-uuid"), .text(historyID.uuidString), .text("/tmp/original"), .text("/tmp/trash"), .blob(Data()), .text("2026-09-25T00:00:00Z")]
        )
        XCTAssertThrowsError(try repo.undoItems(historyID: historyID)) { error in
            XCTAssertEqual(error as? SQLiteDatabaseError, .invalidColumn("id"))
        }
    }

    func testMalformedConservedDecisionIsReportedInsteadOfWeakeningProtection() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite")); let repo = try CleanerRepository(database: db)
        try db.execute(
            "INSERT INTO cleaner_user_decisions(path,decision,updated_at) VALUES(?,'keep',?)",
            bindings: [.blob(Data([0x00, 0x01])), .text("2026-09-25T00:00:00Z")]
        )
        XCTAssertThrowsError(try repo.keptPaths()) { error in
            XCTAssertEqual(error as? SQLiteDatabaseError, .invalidColumn("path"))
        }
    }

    func testChangedCandidateIsSkippedImmediatelyBeforeExecution() async throws {
        let root=try tempDirectory();defer{try? FileManager.default.removeItem(at:root)};let file=root.appendingPathComponent("cache");try Data("old".utf8).write(to:file);let fp=CleanerFileInspection.fingerprint(at:file)!;var c=CleanerCandidate(url:file,category:.cache,evidences:[.init(strength:.strong,explanation:"test")],confidence:.high,status:.probableResidue,risk:.low,logicalSize:fp.logicalSize,consequence:"cache",selected:true,fingerprint:fp);c.selected=true;try Data("changed-value".utf8).write(to:file);let db=try SQLiteDatabase(url:root.appendingPathComponent("history.sqlite"));let repo=try CleanerRepository(database:db);let history=try HistoryRepository(database:db);let service=CleanerExecutionService(coordinator:OperationCoordinator(),cleanerRepository:repo,history:history);let out=try await service.execute(plan:.init(candidates:[c]),mode:.permanent);XCTAssertEqual(out.summary.skippedCount,1);XCTAssertTrue(FileManager.default.fileExists(atPath:file.path))
    }

    func testInventoryUsesInjectedRootsAndDoesNotFollowSymlinkedApplication() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let appsRoot = root.appendingPathComponent("Apps"); try FileManager.default.createDirectory(at: appsRoot, withIntermediateDirectories: true)
        let real = appsRoot.appendingPathComponent("Real.app"); try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let nested = appsRoot.appendingPathComponent("Group/Nested.app"); try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let linked = appsRoot.appendingPathComponent("Linked.app"); try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: real)
        let provider = TestIdentityProvider(paths: [real.path: "com.test.real", nested.path: "com.test.nested"])
        let scan = CleanerInventoryService(identityProvider: provider, standardRoots: []).scan(additionalRoots: [appsRoot])
        XCTAssertEqual(Set(scan.applications.compactMap { $0.identity.bundleID }), Set(["com.test.real", "com.test.nested"]))
        XCTAssertFalse(scan.applications.contains { $0.identity.path == linked.path })
    }

    func testRepositoryTracksTwoCopiesOfSameBundleIndependently() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite")); let repo = try CleanerRepository(database: db)
        let a = CleanerAppInventoryItem(identity: .init(bundleID: "com.test.app", name: "App", path: "/Applications/App.app", volumePath: "/"))
        let b = CleanerAppInventoryItem(identity: .init(bundleID: "com.test.app", name: "App", path: "/Volumes/Test/App.app", volumePath: "/Volumes/Test"))
        try repo.upsertInventory([a,b]); try repo.markMissingInventory(except: Set([a.id]))
        let items = try repo.loadInventory(); XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first(where: { $0.identity.path == a.identity.path })?.availability, .installed)
        XCTAssertEqual(items.first(where: { $0.identity.path == b.identity.path })?.availability, .externalVolumeUnavailable)
    }

    func testSharedAppGroupIsHighRiskAndCannotBeSelected() throws {
        let home = try tempDirectory(); defer { try? FileManager.default.removeItem(at: home) }
        let groups = home.appendingPathComponent("Library/Group Containers"); try FileManager.default.createDirectory(at: groups, withIntermediateDirectories: true)
        let shared = groups.appendingPathComponent("group.shared"); try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let apps = [
            CleanerAppInventoryItem(identity: .init(bundleID: "com.test.a", name: "A", path: "/a.app", appGroups: ["group.shared"])),
            CleanerAppInventoryItem(identity: .init(bundleID: "com.test.b", name: "B", path: "/b.app", appGroups: ["group.shared"])),
        ]
        let result = CleanerAssociationService(homeDirectory: home, systemLibraryRoot: nil).scan(installedApps: apps, historicalApps: apps, keptPaths: [], runningBundleIDs: [])
        let candidate = try XCTUnwrap(result.candidates.first { $0.category == .groupContainer && $0.url.standardizedFileURL.path == shared.standardizedFileURL.path })
        XCTAssertTrue(candidate.isShared); XCTAssertEqual(candidate.risk, .high); XCTAssertFalse(CleanerPlanner.canSelect(candidate))
    }

    func testConservedDecisionWinsOverResidueClassification() throws {
        let home = try tempDirectory(); defer { try? FileManager.default.removeItem(at: home) }
        let caches = home.appendingPathComponent("Library/Caches"); try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        let url = caches.appendingPathComponent("com.test.old"); try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var old = CleanerAppInventoryItem(identity: .init(bundleID: "com.test.old", name: "Old", path: "/missing/Old.app")); old.availability = .missing
        let result = CleanerAssociationService(homeDirectory: home, systemLibraryRoot: nil).scan(installedApps: [], historicalApps: [old], keptPaths: [url.path], runningBundleIDs: [])
        XCTAssertEqual(result.candidates.first?.status, .keptByUser)
        XCTAssertFalse(result.candidates.first?.selected ?? true)
    }

    func testConserveImmediatelyRemovesSelectionAndBlocksReselection() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let candidate = CleanerCandidate(url: root.appendingPathComponent("cache"), category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "fixture", selected: true)
        let kept = CleanerPlanner.markingKept(candidate.id, in: .init(candidates: [candidate]))
        XCTAssertEqual(kept.candidates.first?.status, .keptByUser)
        XCTAssertTrue(kept.selectedCandidates.isEmpty)
        XCTAssertFalse(CleanerPlanner.canSelect(kept.candidates[0]))
        XCTAssertTrue(CleanerPlanner.settingSelection(true, candidateID: candidate.id, in: kept).selectedCandidates.isEmpty)
    }

    func testBundleIDPrefixDoesNotCreateStrongAssociation() throws {
        let home = try tempDirectory(); defer { try? FileManager.default.removeItem(at: home) }
        let caches = home.appendingPathComponent("Library/Caches")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        let unrelated = caches.appendingPathComponent("com.test.applicationExtra")
        try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: true)
        var app = CleanerAppInventoryItem(identity: .init(bundleID: "com.test.application", name: "Application", path: "/missing/Application.app"))
        app.availability = .missing
        let result = CleanerAssociationService(homeDirectory: home, systemLibraryRoot: nil).scan(installedApps: [], historicalApps: [app], keptPaths: [], runningBundleIDs: [])
        XCTAssertTrue(result.candidates.isEmpty, "Un prefijo sin identidad propia no debe atribuirse a la app")
    }

    func testUnsignedUninstallDoesNotIncludeOtherUnsignedApplicationData() throws {
        let home = try tempDirectory(); defer { try? FileManager.default.removeItem(at: home) }
        let caches = home.appendingPathComponent("Library/Caches")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caches.appendingPathComponent("Alpha"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caches.appendingPathComponent("Beta"), withIntermediateDirectories: true)
        let appRoot = home.appendingPathComponent("Applications")
        try FileManager.default.createDirectory(at: appRoot, withIntermediateDirectories: true)
        let appURL = appRoot.appendingPathComponent("Alpha.app")
        try FileManager.default.createDirectory(at: appURL, withIntermediateDirectories: true)
        let alpha = CleanerAppInventoryItem(identity: .init(bundleID: nil, name: "Alpha", path: appURL.path))
        let beta = CleanerAppInventoryItem(identity: .init(bundleID: nil, name: "Beta", path: appRoot.appendingPathComponent("Beta.app").path))
        let analyzer = CleanerUninstallAnalyzer(identityProvider: TestIdentityProvider(paths: [:]), associationService: CleanerAssociationService(homeDirectory: home, systemLibraryRoot: nil))
        let result = analyzer.analyze(application: alpha, historicalApps: [alpha, beta], keptPaths: [], safeSelection: false)
        XCTAssertTrue(result.plan.candidates.contains { $0.url.lastPathComponent == "Alpha" })
        XCTAssertFalse(result.plan.candidates.contains { $0.url.lastPathComponent == "Beta" })
    }

    func testBrokenLaunchItemIsDetectedWithoutTouchingRealLaunchAgents() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let plist = root.appendingPathComponent("broken.plist")
        let object: [String: Any] = ["Label": "test", "Program": "/definitely/missing/zeuve-test", "AssociatedBundleIdentifiers": ["com.test.app"]]
        let data = try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0); try data.write(to: plist)
        let result = CleanerLaunchItemScanner(roots: [root]).scan(); let candidate = try XCTUnwrap(result.candidates.first)
        XCTAssertEqual(candidate.category, .launchItem); XCTAssertEqual(candidate.status, .possibleResidue); XCTAssertFalse(candidate.selected)
    }

    func testOldInstallerIsNeverAutomaticallySelected() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let installer = root.appendingPathComponent("old.dmg"); try Data("installer".utf8).write(to: installer)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -120 * 86_400)], ofItemAtPath: installer.path)
        let candidate = try XCTUnwrap(CleanerInstallerScanner().scan(roots: [root], olderThanDays: 90).first)
        XCTAssertEqual(candidate.category, .installer); XCTAssertEqual(candidate.confidence, .low); XCTAssertFalse(candidate.canBeSafelyPreselected)
    }

    func testOverlappingInstallerRootsDoNotDuplicateCandidates() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let nested = root.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let installer = nested.appendingPathComponent("old.dmg")
        try Data("fixture".utf8).write(to: installer)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -120 * 86_400)], ofItemAtPath: installer.path)
        let candidates = CleanerInstallerScanner().scan(roots: [root, nested], olderThanDays: 90)
        XCTAssertEqual(candidates.count, 1)
    }

    func testXcodeScannerExcludesArchivesAndAvoidsOverlappingDerivedDataRoot() throws {
        let home = try tempDirectory(); defer { try? FileManager.default.removeItem(at: home) }
        let derived = home.appendingPathComponent("Library/Developer/Xcode/DerivedData/Project-A"); try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let archive = home.appendingPathComponent("Library/Developer/Xcode/Archives/Keep.xcarchive"); try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        let items = CleanerDevelopmentScanner(homeDirectory: home).scanXcode()
        XCTAssertEqual(items.count, 1); XCTAssertEqual(items.first?.url.standardizedFileURL.path, derived.standardizedFileURL.path); XCTAssertFalse(items.contains { $0.url.path.contains("Archives") })
    }

    func testUninstallDoesNotRemoveRelatedDataWhenApplicationIsNotSelected() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("App.app"); let related = root.appendingPathComponent("cache")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true); try Data("cache".utf8).write(to: related)
        let appFP = try XCTUnwrap(CleanerFileInspection.fingerprint(at: app)); let relatedFP = try XCTUnwrap(CleanerFileInspection.fingerprint(at: related))
        let appCandidate = CleanerCandidate(url: app, category: .application, associatedAppName: "App", associatedBundleID: "com.test.app", evidences: [], confidence: .high, status: .notResidue, risk: .medium, consequence: "app", selected: false, fingerprint: appFP)
        let relatedCandidate = CleanerCandidate(url: related, category: .cache, associatedAppName: "App", associatedBundleID: "com.test.app", evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "cache", selected: true, fingerprint: relatedFP)
        let output = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: nil, history: nil).execute(plan: .init(candidates: [appCandidate, relatedCandidate]), mode: .permanent, kind: "uninstall")
        XCTAssertEqual(output.summary.removedCount, 0); XCTAssertTrue(FileManager.default.fileExists(atPath: related.path))
    }

    func testUndoRehydratesFromReopenedDatabaseAndRejectsChangedOrOccupiedItems() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("db.sqlite")
        let db = try SQLiteDatabase(url: databaseURL)
        let repo = try CleanerRepository(database: db); let history = try HistoryRepository(database: db)
        let file = root.appendingPathComponent("cache"); let contents = Data("recoverable original".utf8)
        try contents.write(to: file)
        let fingerprint = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        let candidate = CleanerCandidate(url: file, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "synthetic", selected: true, fingerprint: fingerprint)
        let mutator = TestTrashMutator(trashRoot: root.appendingPathComponent("Trash"))
        let execution = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: repo, history: history, mutator: mutator).execute(plan: .init(candidates: [candidate]), mode: .trash)
        let reopened = try SQLiteDatabase(url: databaseURL)
        let reloadedRepository = try CleanerRepository(database: reopened)
        let undo = CleanerUndoService(coordinator: OperationCoordinator(), repository: reloadedRepository, history: try HistoryRepository(database: reopened), mutator: mutator, trashRoots: [mutator.trashRoot])
        let recoveredID = try await undo.latestRecoverableHistoryID()
        XCTAssertEqual(recoveredID, execution.historyID)
        try Data("conflict".utf8).write(to: file)
        let conflictedID = try await undo.latestRecoverableHistoryID(); XCTAssertNil(conflictedID)
        try FileManager.default.removeItem(at: file)
        let item = try XCTUnwrap(reloadedRepository.undoItems(historyID: execution.historyID).first)
        let wrongTrash = CleanerUndoService(coordinator: OperationCoordinator(), repository: reloadedRepository, history: history, mutator: mutator, trashRoots: [root.appendingPathComponent("OtherTrash")])
        let unsafeID = try await wrongTrash.latestRecoverableHistoryID(); XCTAssertNil(unsafeID)
        let restored = try await undo.undo(historyID: execution.historyID)
        XCTAssertEqual(restored.summary.restoredCount, 1); XCTAssertEqual(try Data(contentsOf: file), contents)
        let noID = try await undo.latestRecoverableHistoryID(); XCTAssertNil(noID)
        let nextFP = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        let next = CleanerCandidate(url: file, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "synthetic", selected: true, fingerprint: nextFP)
        let moved = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: repo, history: history, mutator: mutator).execute(plan: .init(candidates: [next]), mode: .trash)
        let changed = try XCTUnwrap(repo.undoItems(historyID: moved.historyID).first)
        try Data("changed object".utf8).write(to: changed.trashURL)
        let changedID = try await undo.latestRecoverableHistoryID(); XCTAssertNil(changedID)
        XCTAssertFalse(FileManager.default.fileExists(atPath: item.originalURL.path))
        XCTAssertTrue(try undo.hasPendingItems(historyID: moved.historyID))
    }

    func testTrashOperationCanBeUndoneAndConflictNeverOverwrites() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite")); let repo = try CleanerRepository(database: db); let history = try HistoryRepository(database: db)
        let file = root.appendingPathComponent("cache"); try Data("old".utf8).write(to: file); let fp = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        let candidate = CleanerCandidate(url: file, category: .cache, evidences: [.init(strength: .strong, explanation: "test")], confidence: .high, status: .probableResidue, risk: .low, logicalSize: fp.logicalSize, consequence: "cache", selected: true, fingerprint: fp)
        let mutator = TestTrashMutator(trashRoot: root.appendingPathComponent("TestTrash", isDirectory: true))
        let execution = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: repo, history: history, mutator: mutator).execute(plan: .init(candidates: [candidate]), mode: .trash)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path)); XCTAssertEqual(execution.summary.removedCount, 1)
        let undo = CleanerUndoService(coordinator: OperationCoordinator(), repository: repo, history: history, mutator: mutator, trashRoots: [mutator.trashRoot])
        let restored = try await undo.undo(historyID: execution.historyID); XCTAssertEqual(restored.summary.restoredCount, 1); XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        let secondFP = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        let second = CleanerCandidate(url: file, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "cache", selected: true, fingerprint: secondFP)
        let execution2 = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: repo, history: history, mutator: mutator).execute(plan: .init(candidates: [second]), mode: .trash)
        try Data("new object".utf8).write(to: file)
        let conflicted = try await undo.undo(historyID: execution2.historyID); XCTAssertEqual(conflicted.summary.results.first?.status, .restoreConflict)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "new object")
    }

    func testLateConserveDecisionSkipsPreviouslySelectedCandidate() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite"))
        let repo = try CleanerRepository(database: db)
        let file = root.appendingPathComponent("cache")
        try Data("keep".utf8).write(to: file)
        let fingerprint = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        let candidate = CleanerCandidate(url: file, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "fixture", selected: true, fingerprint: fingerprint)
        try repo.keep(path: file.path, value: true)
        let output = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: repo, history: nil).execute(plan: .init(candidates: [candidate]), mode: .permanent)
        XCTAssertEqual(output.summary.skippedCount, 1)
        XCTAssertEqual(try Data(contentsOf: file), Data("keep".utf8))
    }

    func testPermanentRemovalAffectsOnlySelectedDisposableFixture() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let selected = root.appendingPathComponent("selected")
        let untouched = root.appendingPathComponent("untouched")
        try Data("remove".utf8).write(to: selected)
        try Data("keep".utf8).write(to: untouched)
        let fingerprint = try XCTUnwrap(CleanerFileInspection.fingerprint(at: selected))
        let candidate = CleanerCandidate(url: selected, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "fixture", selected: true, fingerprint: fingerprint)
        let output = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: nil, history: nil).execute(plan: .init(candidates: [candidate]), mode: .permanent)
        XCTAssertEqual(output.summary.removedCount, 1)
        XCTAssertFalse(output.undoAvailable)
        XCTAssertFalse(FileManager.default.fileExists(atPath: selected.path))
        XCTAssertEqual(try Data(contentsOf: untouched), Data("keep".utf8))
    }

    func testPartialUndoKeepsRemainingItemAvailableForRetry() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite"))
        let repo = try CleanerRepository(database: db)
        let history = try HistoryRepository(database: db)
        let mutator = TestTrashMutator(trashRoot: root.appendingPathComponent("TestTrash"))
        let files = [root.appendingPathComponent("one"), root.appendingPathComponent("two")]
        var candidates: [CleanerCandidate] = []
        for (index, file) in files.enumerated() {
            try Data("original-\(index)".utf8).write(to: file)
            let fingerprint = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
            candidates.append(.init(url: file, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "fixture", selected: true, fingerprint: fingerprint))
        }
        let output = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: repo, history: history, mutator: mutator).execute(plan: .init(candidates: candidates), mode: .trash)
        XCTAssertEqual(output.summary.removedCount, 2)
        try Data("conflict".utf8).write(to: files[0])
        let undo = CleanerUndoService(coordinator: OperationCoordinator(), repository: repo, history: history, mutator: mutator, trashRoots: [mutator.trashRoot])
        let partial = try await undo.undo(historyID: output.historyID)
        XCTAssertEqual(partial.summary.restoredCount, 1)
        XCTAssertTrue(try undo.hasPendingItems(historyID: output.historyID))
        XCTAssertEqual(try Data(contentsOf: files[0]), Data("conflict".utf8))
        try FileManager.default.removeItem(at: files[0])
        let completed = try await undo.undo(historyID: output.historyID)
        XCTAssertEqual(completed.summary.restoredCount, 1)
        XCTAssertFalse(try undo.hasPendingItems(historyID: output.historyID))
        XCTAssertEqual(try Data(contentsOf: files[0]), Data("original-0".utf8))
        XCTAssertEqual(try Data(contentsOf: files[1]), Data("original-1".utf8))
    }

    func testHistoryFailureDoesNotHideCompletedTrashMoveOrUndo() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite"))
        let repo = try CleanerRepository(database: db)
        let history = try HistoryRepository(database: db)
        try db.execute("CREATE TRIGGER qa_history_failure BEFORE INSERT ON operation_history BEGIN SELECT RAISE(ABORT, 'qa history failure'); END")
        let file = root.appendingPathComponent("cache")
        try Data("fixture".utf8).write(to: file)
        let fp = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        let candidate = CleanerCandidate(url: file, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "fixture", selected: true, fingerprint: fp)
        let mutator = TestTrashMutator(trashRoot: root.appendingPathComponent("TestTrash"))
        let output = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: repo, history: history, mutator: mutator).execute(plan: .init(candidates: [candidate]), mode: .trash)
        XCTAssertEqual(output.summary.removedCount, 1)
        XCTAssertTrue(output.undoAvailable)
        XCTAssertNotNil(output.historyWarning)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let undone = try await CleanerUndoService(coordinator: OperationCoordinator(), repository: repo, history: history, mutator: mutator, trashRoots: [mutator.trashRoot]).undo(historyID: output.historyID)
        XCTAssertEqual(undone.summary.restoredCount, 1)
        XCTAssertEqual(try Data(contentsOf: file), Data("fixture".utf8))
    }

    func testUndoHistoryUpdateFailureReturnsWarningAfterRestoringFiles() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite"))
        let repo = try CleanerRepository(database: db)
        let history = try HistoryRepository(database: db)
        let coordinator = OperationCoordinator()
        let file = root.appendingPathComponent("cache")
        try Data("fixture".utf8).write(to: file)
        let fingerprint = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        let candidate = CleanerCandidate(url: file, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "fixture", selected: true, fingerprint: fingerprint)
        let mutator = TestTrashMutator(trashRoot: root.appendingPathComponent("TestTrash"))
        let execution = try await CleanerExecutionService(coordinator: coordinator, cleanerRepository: repo, history: history, mutator: mutator).execute(plan: .init(candidates: [candidate]), mode: .trash)
        try db.execute("CREATE TRIGGER qa_history_update_failure BEFORE UPDATE ON operation_history BEGIN SELECT RAISE(ABORT, 'qa history update failure'); END")

        let output = try await CleanerUndoService(coordinator: coordinator, repository: repo, history: history, mutator: mutator, trashRoots: [mutator.trashRoot]).undo(historyID: execution.historyID)

        XCTAssertEqual(output.summary.restoredCount, 1)
        XCTAssertNotNil(output.historyWarning)
        XCTAssertEqual(try Data(contentsOf: file), Data("fixture".utf8))
        let currentOperation = await coordinator.current()
        XCTAssertNil(currentOperation)
    }

    func testUndoRegistrationFailureRollsTrashMoveBack() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite"))
        let repo = try CleanerRepository(database: db)
        let history = try HistoryRepository(database: db)
        try db.execute("CREATE TRIGGER qa_undo_failure BEFORE INSERT ON cleaner_undo_items BEGIN SELECT RAISE(ABORT, 'qa undo failure'); END")
        let file = root.appendingPathComponent("cache")
        try Data("fixture".utf8).write(to: file)
        let fp = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        let candidate = CleanerCandidate(url: file, category: .cache, evidences: [], confidence: .high, status: .probableResidue, risk: .low, consequence: "fixture", selected: true, fingerprint: fp)
        let trash = root.appendingPathComponent("TestTrash")
        let output = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: repo, history: history, mutator: TestTrashMutator(trashRoot: trash)).execute(plan: .init(candidates: [candidate]), mode: .trash)
        XCTAssertEqual(output.summary.failedCount, 1)
        XCTAssertFalse(output.undoAvailable)
        XCTAssertEqual(try Data(contentsOf: file), Data("fixture".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path).count, 0)
    }

    func testSystemTrashAndUndoRestoreDisposableFileIntact() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("qa.sqlite"))
        let repository = try CleanerRepository(database: db)
        let history = try HistoryRepository(database: db)
        let file = root.appendingPathComponent("zeuve-cleaner-qa-cache")
        let original = Data("contenido de prueba recuperable".utf8)
        try original.write(to: file)
        let fingerprint = try XCTUnwrap(CleanerFileInspection.fingerprint(at: file))
        let candidate = CleanerCandidate(url: file, category: .cache, evidences: [], confidence: .high, status: .regenerable, risk: .low, logicalSize: fingerprint.logicalSize, consequence: "fixture", selected: true, fingerprint: fingerprint)
        let output = try await CleanerExecutionService(coordinator: OperationCoordinator(), cleanerRepository: repository, history: history).execute(plan: .init(candidates: [candidate]), mode: .trash)
        XCTAssertEqual(output.summary.removedCount, 1)
        let trash = try XCTUnwrap(output.summary.results.first?.trashPath)
        defer { try? FileManager.default.removeItem(atPath: trash) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: trash))
        let restored = try await CleanerUndoService(coordinator: OperationCoordinator(), repository: repository, history: history).undo(historyID: output.historyID)
        XCTAssertEqual(restored.summary.restoredCount, 1)
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testClearingInventoryPreservesConservedDecisions() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let db = try SQLiteDatabase(url: root.appendingPathComponent("db.sqlite")); let repo = try CleanerRepository(database: db)
        try repo.keep(path: "/private/user/data", value: true); try repo.clearInventoryHistory()
        XCTAssertTrue(try repo.keptPaths().contains("/private/user/data"))
    }

    func testUninstallSelectionKeepsApplicationAndNeverAutoSelectsPreferences() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let app = CleanerCandidate(url: root.appendingPathComponent("App.app"), category: .application, associatedBundleID: "com.test.app", evidences: [], confidence: .high, status: .notResidue, risk: .medium, consequence: "app", selected: true)
        let cache = CleanerCandidate(url: root.appendingPathComponent("cache"), category: .cache, associatedBundleID: "com.test.app", evidences: [], confidence: .high, status: .notResidue, risk: .low, consequence: "cache")
        let preference = CleanerCandidate(url: root.appendingPathComponent("preference"), category: .preference, associatedBundleID: "com.test.app", evidences: [], confidence: .high, status: .notResidue, risk: .high, containsPotentialUserData: true, consequence: "preference", selected: true)
        let safe = CleanerPlanner.selectingSafeUninstallItems(in: .init(candidates: [app, cache, preference]))
        XCTAssertTrue(safe.candidates[0].selected)
        XCTAssertTrue(safe.candidates[1].selected)
        XCTAssertFalse(safe.candidates[2].selected)
        let withoutApp = CleanerPlanner.settingUninstallSelection(false, candidateID: app.id, in: safe)
        XCTAssertEqual(withoutApp.selectedCandidates.count, 0)
        let invalid = CleanerPlanner.settingUninstallSelection(true, candidateID: cache.id, in: withoutApp)
        XCTAssertEqual(invalid.selectedCandidates.count, 0)
    }

    func testRecursiveSizeUsesFileSizesAndStopsAtSymlink() throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let bundle = root.appendingPathComponent("Bundle.app")
        try FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 19).write(to: bundle.appendingPathComponent("Contents/one"))
        try Data(repeating: 2, count: 23).write(to: bundle.appendingPathComponent("Contents/two"))
        try FileManager.default.createSymbolicLink(at: bundle.appendingPathComponent("linked"), withDestinationURL: root)
        XCTAssertEqual(CleanerFileInspection.recursiveSize(at: bundle).logical, 42)
        XCTAssertEqual(CleanerFileInspection.fingerprint(at: bundle)?.logicalSize, 42)
    }

    func testSpotlightDiscoveryCompletesWhenTaskWasCancelledBeforeStarting() async {
        let gate = AsyncStream<Void>.makeStream()
        let task = Task {
            for await _ in gate.stream { break }
            return await CleanerSpotlightApplicationDiscovery().discoverApplications()
        }
        task.cancel()
        gate.continuation.yield(())
        let result = await task.value
        XCTAssertEqual(result.status, .cancelled)
    }

    func testSpotlightDiscoveryHasABoundedActiveQuery() async {
        let clock = ContinuousClock()
        let started = clock.now
        let result = await CleanerSpotlightApplicationDiscovery(timeout: .milliseconds(50)).discoverApplications()
        XCTAssertLessThan(started.duration(to: clock.now), .seconds(3))
        XCTAssertNotEqual(result.status, .cancelled)
    }

    func testIncompleteDiscoveryProtectsHistoricallyInstalledApplications() {
        let current = CleanerAppInventoryItem(identity: .init(bundleID: "com.test.current", name: "Current", path: "/Applications/Current.app"))
        let historical = CleanerAppInventoryItem(identity: .init(bundleID: "com.test.external", name: "External", path: "/Volumes/External/External.app"))
        var knownMissing = CleanerAppInventoryItem(identity: .init(bundleID: "com.test.missing", name: "Missing", path: "/Applications/Missing.app"))
        knownMissing.availability = .missing
        XCTAssertFalse(CleanerAnalysisService.canConfirmAbsentApplications(discoveryStatus: .timedOut, inaccessibleLocations: []))
        XCTAssertFalse(CleanerAnalysisService.canConfirmAbsentApplications(discoveryStatus: .complete, inaccessibleLocations: ["/Applications"]))
        let protected = CleanerAnalysisService.applicationsForAssociation(current: [current], historical: [historical, knownMissing], canConfirmAbsent: false)
        XCTAssertEqual(Set(protected.map(\.id)), Set([current.id, historical.id]))
        let complete = CleanerAnalysisService.applicationsForAssociation(current: [current], historical: [historical], canConfirmAbsent: true)
        XCTAssertEqual(complete.map(\.id), [current.id])
    }

}
