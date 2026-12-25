import Foundation
public enum CleanerPlanner{
    public static func plan(candidates:[CleanerCandidate],selectSafeItems:Bool)->CleanerRemovalPlan{
        let planned=candidates.map{copy($0,selected:selectSafeItems && $0.canBeSafelyPreselected)}
        // Lo que se va a retirar aparece primero; marcar o desmarcar después no reordena la lista.
        return .init(candidates:planned.filter(\.selected)+planned.filter{!$0.selected})
    }
    public static func settingSelection(_ selected:Bool,candidateID:UUID,in plan:CleanerRemovalPlan)->CleanerRemovalPlan{.init(candidates:plan.candidates.map{$0.id==candidateID ? copy($0,selected:selected && canSelect($0)):$0})}
    public static func settingUninstallSelection(_ selected:Bool,candidateID:UUID,in plan:CleanerRemovalPlan)->CleanerRemovalPlan{
        guard let application=plan.candidates.first(where:{$0.category == .application}) else{return plan}
        if candidateID == application.id {
            let appSelected=selected && canSelect(application)
            return .init(candidates:plan.candidates.map{candidate in
                if candidate.id == application.id{return copy(candidate,selected:appSelected)}
                return appSelected ? candidate:copy(candidate,selected:false)
            })
        }
        guard application.selected else{return plan}
        return settingSelection(selected,candidateID:candidateID,in:plan)
    }
    public static func selectingSafeUninstallItems(in plan:CleanerRemovalPlan)->CleanerRemovalPlan{
        guard let application=plan.candidates.first(where:{$0.category == .application}),application.selected else{
            return .init(candidates:plan.candidates.map{copy($0,selected:false)})
        }
        return .init(candidates:plan.candidates.map{$0.id == application.id ? $0:copy($0,selected:$0.canBeSafelyPreselected)})
    }
    public static func canSelect(_ c:CleanerCandidate)->Bool{!c.isShared && !c.requiresAdministrator && !c.applicationRunning && c.status != .applicationUnavailable && c.status != .keptByUser}
    public static func markingKept(_ candidateID:UUID,in plan:CleanerRemovalPlan)->CleanerRemovalPlan{
        .init(candidates:plan.candidates.map{$0.id == candidateID ? copy($0,selected:false,status:.keptByUser):$0})
    }
    public static func copy(_ c:CleanerCandidate,selected:Bool,status:CleanerResidueStatus? = nil)->CleanerCandidate{.init(id:c.id,url:c.url,category:c.category,associatedAppName:c.associatedAppName,associatedBundleID:c.associatedBundleID,evidences:c.evidences,confidence:c.confidence,status:status ?? c.status,risk:c.risk,logicalSize:c.logicalSize,allocatedSize:c.allocatedSize,containsPotentialUserData:c.containsPotentialUserData,isShared:c.isShared,requiresAdministrator:c.requiresAdministrator,applicationRunning:c.applicationRunning,consequence:c.consequence,selected:selected,fingerprint:c.fingerprint)}
}
