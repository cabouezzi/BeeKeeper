import Foundation

enum GameSimulation {
    static func advance(state: inout GameState, to now: Date, offline: Bool) throws {
        for index in state.account.apiaries.indices {
            try advance(&state.account.apiaries[index], to: now, offline: offline || state.account.apiaries[index].id != state.activeApiaryID)
        }
    }

    private static func advance(_ apiary: inout ApiaryState, to now: Date, offline: Bool) throws {
        let seconds = now.timeIntervalSince(apiary.lastSimulatedAt)
        guard seconds >= 0 else { throw GameRuleError.invalidTime }
        apiary.wildBeeCount = max(0, apiary.wildBeeCount - Float(5 * seconds / 86400))
        for key in apiary.wildGenePool.keys { apiary.wildGenePool[key, default: 0] -= Float(seconds / 604800) }
        for bee in apiary.bees {
            guard let id = bee.assignedStructureID, let index = apiary.structures.firstIndex(where: { $0.id == id }) else { continue }
            produce(for: bee, in: &apiary.structures[index], factor: Float(seconds * (offline ? 0.7 : 0.25)))
        }
        apiary.lastSimulatedAt = now
    }

    private static func produce(for bee: BeeState, in structure: inout StructureState, factor: Float) {
        let honeyLevel = bee.genes.filter { $0.rawValue.hasPrefix("enzymes") }.count
        let pollenLevel = bee.genes.filter { $0.rawValue.hasPrefix("electricCharge") }.count
        switch structure.contents {
        case .flower(var flower):
            var amount = ResourceState(pollen: 2 * powf(1.05, Float(pollenLevel)) * factor)
            flower.storage.containing.fill(&amount, cap: flower.storage.maximum)
            structure.contents = .flower(flower)
        case .hive(var hive):
            var amount = ResourceState(
                honey: 3 * powf(1.05, Float(honeyLevel)) * factor,
                pollen: 2 * powf(1.05, Float(pollenLevel)) * factor
            )
            for index in hive.honeycombs.indices {
                var comb = hive.honeycombs[index]
                if comb.kind == .pollen && comb.storage.containing.beeBread > 0 { continue }
                comb.storage.containing.fill(&amount, cap: comb.storage.maximum)
                if comb.kind == .pollen && comb.storage.maximum.pollen > 0 && comb.storage.containing.pollen >= comb.storage.maximum.pollen {
                    comb.storage.containing = ResourceState(beeBread: 1)
                }
                hive.honeycombs[index] = comb
            }
            structure.contents = .hive(hive)
        default: break
        }
    }
}
