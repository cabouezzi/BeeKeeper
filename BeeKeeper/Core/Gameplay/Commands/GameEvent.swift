import Foundation

enum GameEvent: Sendable {
    case renameAccount(String)
    case selectApiary(UUID)
    case moveStructure(apiaryID: UUID, structureID: UUID, area: GridRect)
    case buyStructure(apiaryID: UUID, kind: StructureKind, id: UUID, area: GridRect, at: Date)
    case assignBee(apiaryID: UUID, beeID: UUID, structureID: UUID?)
    case releaseBees(apiaryID: UUID)
    case collect(apiaryID: UUID, structureID: UUID)
    case startResearch(gene: GeneID, at: Date)
    case claimResearch(at: Date)
    case startIncubation(apiaryID: UUID, structureID: UUID, beeID: UUID, at: Date)
    case hatchBee(apiaryID: UUID, structureID: UUID, name: String, at: Date)
    case startHoneycomb(apiaryID: UUID, hiveID: UUID, honeycombID: UUID, at: Date)
    case claimHoneycomb(apiaryID: UUID, hiveID: UUID, at: Date)
    case advanceTime(to: Date, offline: Bool = false)
}
