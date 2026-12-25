import Foundation
public struct CleanerUninstallAnalysis:Sendable{public let application:CleanerAppInventoryItem;public let plan:CleanerRemovalPlan;public let officialUninstaller:CleanerOfficialUninstaller?;public let isRunning:Bool}
public struct CleanerUninstallAnalyzer{
    let fileManager:FileManager;let identityProvider:any CleanerAppIdentityProviding;let associationService:CleanerAssociationService
    public init(fileManager:FileManager = .default,identityProvider:any CleanerAppIdentityProviding=SystemCleanerAppIdentityProvider(),associationService:CleanerAssociationService?=nil){self.fileManager=fileManager;self.identityProvider=identityProvider;self.associationService=associationService ?? CleanerAssociationService(fileManager:fileManager)}
    public func analyze(application:CleanerAppInventoryItem,historicalApps:[CleanerAppInventoryItem],keptPaths:Set<String>,safeSelection:Bool)->CleanerUninstallAnalysis{
        let bundle = application.identity.bundleID
        let runningBundleIDs = identityProvider.runningBundleIdentifiers()
        let running = bundle.map(runningBundleIDs.contains) ?? false
        let knownApps = historicalApps.filter { $0.id != application.id } + [application]
        var selectedApplication = application
        if selectedApplication.availability == .missing { selectedApplication.availability = .installed }
        let presentApps = historicalApps.filter { $0.id != application.id && $0.availability != .missing } + [selectedApplication]
        let association = associationService.scan(
            installedApps: presentApps, historicalApps: knownApps, keptPaths: keptPaths,
            runningBundleIDs: runningBundleIDs, preferredApplication: application
        )
        let appURL=URL(fileURLWithPath:application.identity.path);let fp=CleanerFileInspection.fingerprint(at:appURL,fileManager:fileManager,shouldCancel:{Task.isCancelled})
        let needsAdmin = !fileManager.isWritableFile(atPath:appURL.deletingLastPathComponent().path)
        let appCandidate=CleanerCandidate(url:appURL,category:.application,associatedAppName:application.identity.name,associatedBundleID:bundle,evidences:[.init(strength:.strong,explanation:"Es la aplicación seleccionada para desinstalar.")],confidence:.high,status:.notResidue,risk:.medium,logicalSize:fp?.logicalSize,allocatedSize:fp?.allocatedSize,requiresAdministrator:needsAdmin,applicationRunning:running,consequence:"Eliminará la aplicación. Sus datos relacionados se revisan por separado.",selected:!running && !needsAdmin,fingerprint:fp)
        var related=association.candidates.filter{ candidate in
            bundle.map { candidate.associatedBundleID == $0 }
                ?? (candidate.associatedBundleID == nil && candidate.associatedAppName == application.identity.name)
        }.map{ c in CleanerPlanner.copy(c,selected:safeSelection && c.canBeSafelyPreselected) }
        related.insert(appCandidate,at:0)
        return .init(application:application,plan:.init(candidates:related),officialUninstaller:CleanerOfficialUninstallerDetector(identityProvider:identityProvider).detect(for:application),isRunning:running)
    }
}
