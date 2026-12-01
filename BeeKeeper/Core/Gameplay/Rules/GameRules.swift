import Foundation

enum GameRules {
    struct GeneRule {
        let cost: ResourceState
        let prerequisites: Set<GeneID>
    }

    private static let costs: [String: (Float, Float, Float)] = [
        "enzymesI": (300, 500, 0), "enzymesII": (600, 1000, 0), "enzymesIII": (2400, 4000, 0),
        "engineerI": (1000, 1500, 0), "engineerII": (1500, 3000, 0), "engineerIII": (8000, 15000, 1000),
        "furI": (400, 500, 0), "furII": (1500, 3000, 0),
        "electricChargeI": (250, 2000, 0), "electricChargeII": (750, 4000, 0), "electricChargeIII": (1500, 10000, 500),
        "stripesI": (300, 800, 0), "stripesII": (800, 1800, 0), "stripesIII": (7500, 15000, 600),
        "stingerI": (500, 500, 0), "stingerII": (2000, 2000, 0), "stingerIII": (16000, 20000, 1000),
        "venomI": (2000, 1200, 0), "venomII": (5500, 2800, 0), "beeBread": (22000, 30000, 0),
        "sustainability": (40000, 15000, 5000), "bioluminescence": (37500, 75000, 1000), "royalJelly": (50000, 25000, 1000)
    ]

    private static let requirements: [String: [String]] = [
        "enzymesII": ["enzymesI"], "enzymesIII": ["enzymesII"], "engineerI": ["enzymesI"],
        "engineerII": ["engineerI"], "engineerIII": ["engineerII"], "furII": ["furI"],
        "stingerI": ["furI"], "stripesI": ["furI"], "electricChargeI": ["furI"],
        "electricChargeII": ["electricChargeI"], "electricChargeIII": ["electricChargeII"],
        "stripesII": ["stripesI"], "stripesIII": ["stripesII"], "stingerII": ["stingerI"],
        "stingerIII": ["stingerII"], "venomI": ["stingerI"], "venomII": ["venomI"],
        "beeBread": ["engineerIII", "electricChargeIII"], "sustainability": ["enzymesIII", "engineerII"],
        "bioluminescence": ["enzymesIII", "stripesIII"]
    ]

    static func geneRule(_ gene: GeneID) -> GeneRule? {
        guard let cost = costs[gene.rawValue] else { return nil }
        return GeneRule(cost: ResourceState(honey: cost.0, pollen: cost.1, beeBread: cost.2), prerequisites: Set((requirements[gene.rawValue] ?? []).map { GeneID(rawValue: $0) }))
    }

    static func structureCost(_ kind: StructureKind) -> ResourceState {
        switch kind {
        case .hive: ResourceState(honey: 1000, pollen: 3000)
        case .incubator: ResourceState(honey: 60000, pollen: 42500)
        case .honeyStorage: ResourceState(honey: 1250, pollen: 3000)
        case .pollenStorage: ResourceState(honey: 3000, pollen: 1250)
        case .daisy: ResourceState(honey: 100, pollen: 100)
        case .lavender: ResourceState(honey: 500, pollen: 750)
        case .rose: ResourceState(honey: 1000, pollen: 1500)
        }
    }

    static func makeStructure(kind: StructureKind, id: UUID, area: GridRect, at date: Date) -> StructureState {
        let contents: StructureContents
        let workers: Int
        switch kind {
        case .hive: contents = .hive(HiveState(honeycombs: [], currentConstruction: nil)); workers = 1
        case .incubator: contents = .incubator(nil); workers = 0
        case .honeyStorage: contents = .storage(StorageState(containing: ResourceState(), maximum: ResourceState(honey: 7000))); workers = 0
        case .pollenStorage: contents = .storage(StorageState(containing: ResourceState(), maximum: ResourceState(pollen: 7000))); workers = 0
        case .daisy, .lavender, .rose:
            let maximum: Float = kind == .daisy ? 100 : kind == .lavender ? 300 : 750
            workers = kind == .daisy ? 2 : kind == .lavender ? 3 : 4
            contents = .flower(FlowerState(storage: StorageState(containing: ResourceState(), maximum: ResourceState(pollen: maximum)), datePlanted: date, lifespan: 0))
        }
        return StructureState(id: id, kind: kind, level: 1, area: area, maximumAssignedBees: workers, contents: contents)
    }

    static func incubationDuration(beeCount: Int, unlockedGeneCount: Int) -> TimeInterval {
        15 * pow(Double(unlockedGeneCount) + 1, Double(beeCount))
    }

    static func incubationCost(_ count: Int) -> ResourceState {
        switch count {
        case 0, 1: ResourceState()
        case 2...8: ResourceState(honey: count >= 5 ? Float(100 * (count - 4)) : 0, pollen: Float(100 * Int(pow(1.5, Double(count - 2)))))
        case 9: ResourceState(honey: 1000, pollen: 1500, beeBread: 1)
        case 10: ResourceState(honey: 1200, pollen: 2000, beeBread: 2)
        default: ResourceState(honey: 1500, pollen: 3000, beeBread: 3)
        }
    }

    static func incubationOffer(count: Int, tutorial: Bool) -> ResourceState? {
        guard (0..<12).contains(count) else { return nil }
        return tutorial ? ResourceState() : incubationCost(count)
    }

    static func honeycombOffer(count: Int, workers: [BeeState], tutorial: Bool) -> (cost: ResourceState, duration: TimeInterval)? {
        guard (0..<3).contains(count) else { return nil }
        return tutorial && count == 0 ? (ResourceState(), 5) : honeycombTerms(count: count, workers: workers)
    }

    static func honeycombTerms(count: Int, workers: [BeeState]) -> (cost: ResourceState, duration: TimeInterval) {
        var cost = Float(750 * (count + 1))
        var factor = 1.0
        for bee in workers {
            let genes = Set(bee.genes.map(\.rawValue))
            if genes.contains("engineerIII") { cost -= 75; factor -= 0.05 }
            else if genes.contains("engineerII") { cost -= 50; factor -= 0.025 }
            else if genes.contains("engineerI") { cost -= 25; factor -= 0.01 }
        }
        return (ResourceState(honey: max(0, cost)), 3600 * pow(5, Double(count)) * factor)
    }
}
