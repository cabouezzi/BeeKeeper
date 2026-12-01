import Foundation

enum GameRuleError: LocalizedError {
    case missingApiary, missingBee, missingStructure, invalidName, invalidArea
    case overlap, capacity, insufficientResources, invalidGene, missingPrerequisite
    case alreadyUnlocked, jobInProgress, jobMissing, jobIncomplete, duplicateID, invalidTime

    var errorDescription: String? { String(describing: self) }
}

enum GameReducer {
    static func reduce(state: inout GameState, event: GameEvent, tutorial: Bool = false) throws {
        var next = state
        try apply(state: &next, event: event, tutorial: tutorial)
        state = next
    }

    private static func apply(state: inout GameState, event: GameEvent, tutorial: Bool) throws {
        switch event {
        case .renameAccount(let name):
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw GameRuleError.invalidName }
            state.account.name = name
        case .selectApiary(let id):
            guard state.account.apiaries.contains(where: { $0.id == id }) else { throw GameRuleError.missingApiary }
            state.activeApiaryID = id
        case .moveStructure(let apiaryID, let structureID, let area):
            let ai = try apiaryIndex(state, apiaryID)
            let si = try structureIndex(state.account.apiaries[ai], structureID)
            try validateArea(area, in: state.account.apiaries[ai], excluding: structureID)
            state.account.apiaries[ai].structures[si].area = area
        case .buyStructure(let apiaryID, let kind, let id, let area, let date):
            let ai = try apiaryIndex(state, apiaryID)
            guard !state.account.apiaries[ai].structures.contains(where: { $0.id == id }) else { throw GameRuleError.duplicateID }
            try validateArea(area, in: state.account.apiaries[ai])
            try spend(GameRules.structureCost(kind), in: &state.account.apiaries[ai])
            state.account.apiaries[ai].structures.append(GameRules.makeStructure(kind: kind, id: id, area: area, at: date))
        case .assignBee(let apiaryID, let beeID, let structureID):
            let ai = try apiaryIndex(state, apiaryID)
            guard let bi = state.account.apiaries[ai].bees.firstIndex(where: { $0.id == beeID }) else { throw GameRuleError.missingBee }
            if let id = structureID {
                let si = try structureIndex(state.account.apiaries[ai], id)
                let count = state.account.apiaries[ai].bees.filter { $0.id != beeID && $0.assignedStructureID == id }.count
                guard count < state.account.apiaries[ai].structures[si].maximumAssignedBees else { throw GameRuleError.capacity }
            }
            state.account.apiaries[ai].bees[bi].assignedStructureID = structureID
        case .releaseBees(let apiaryID):
            let ai = try apiaryIndex(state, apiaryID)
            let bees = state.account.apiaries[ai].bees
            state.account.apiaries[ai].wildBeeCount += Float(bees.reduce(0) { $0 + $1.genes.count })
            for bee in bees { for gene in bee.genes { state.account.apiaries[ai].wildGenePool[gene, default: 0] += 1 } }
            state.account.apiaries[ai].bees.removeAll()
        case .collect(let apiaryID, let structureID):
            let ai = try apiaryIndex(state, apiaryID)
            let si = try structureIndex(state.account.apiaries[ai], structureID)
            try collect(in: &state.account.apiaries[ai], from: si)
        case .startResearch(let gene, let now):
            guard state.account.activeResearch == nil else { throw GameRuleError.jobInProgress }
            guard let rule = GameRules.geneRule(gene) else { throw GameRuleError.invalidGene }
            guard !state.account.unlockedGenes.contains(gene) else { throw GameRuleError.alreadyUnlocked }
            guard rule.prerequisites.isSubset(of: state.account.unlockedGenes) else { throw GameRuleError.missingPrerequisite }
            let ai = try apiaryIndex(state, state.activeApiaryID)
            try spend(rule.cost, in: &state.account.apiaries[ai])
            state.account.activeResearch = TimedJobState(startDate: now, duration: 3600, endDate: now.addingTimeInterval(3600), reward: gene)
        case .claimResearch(let now):
            guard let job = state.account.activeResearch else { throw GameRuleError.jobMissing }
            guard job.isComplete(at: now) else { throw GameRuleError.jobIncomplete }
            state.account.unlockedGenes.insert(job.reward)
            state.account.activeResearch = nil
        case .startIncubation(let apiaryID, let structureID, let beeID, let now):
            let ai = try apiaryIndex(state, apiaryID)
            let si = try structureIndex(state.account.apiaries[ai], structureID)
            guard case .incubator(let job) = state.account.apiaries[ai].structures[si].contents else { throw GameRuleError.missingStructure }
            guard job == nil else { throw GameRuleError.jobInProgress }
            guard !state.account.apiaries[ai].bees.contains(where: { $0.id == beeID }) else { throw GameRuleError.duplicateID }
            let count = state.account.apiaries[ai].bees.count
            guard let cost = GameRules.incubationOffer(count: count, tutorial: tutorial) else { throw GameRuleError.capacity }
            try spend(cost, in: &state.account.apiaries[ai])
            let duration = GameRules.incubationDuration(beeCount: count, unlockedGeneCount: state.account.unlockedGenes.count)
            let bee = BeeState(id: beeID, nickname: beeID.uuidString, genes: state.account.unlockedGenes, assignedStructureID: nil)
            state.account.apiaries[ai].structures[si].contents = .incubator(TimedJobState(startDate: now, duration: duration, endDate: now.addingTimeInterval(duration), reward: bee))
        case .hatchBee(let apiaryID, let structureID, let name, let now):
            let ai = try apiaryIndex(state, apiaryID)
            let si = try structureIndex(state.account.apiaries[ai], structureID)
            guard case .incubator(let pending) = state.account.apiaries[ai].structures[si].contents, let job = pending else { throw GameRuleError.jobMissing }
            guard job.isComplete(at: now) else { throw GameRuleError.jobIncomplete }
            guard state.account.apiaries[ai].bees.count < 12 else { throw GameRuleError.capacity }
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !state.account.apiaries[ai].bees.contains(where: { $0.nickname == name }) else { throw GameRuleError.invalidName }
            var bee = job.reward
            bee.nickname = name
            state.account.apiaries[ai].bees.append(bee)
            state.account.apiaries[ai].structures[si].contents = .incubator(nil)
        case .startHoneycomb(let apiaryID, let hiveID, let honeycombID, let now):
            let ai = try apiaryIndex(state, apiaryID)
            let si = try structureIndex(state.account.apiaries[ai], hiveID)
            guard case .hive(var hive) = state.account.apiaries[ai].structures[si].contents else { throw GameRuleError.missingStructure }
            guard hive.currentConstruction == nil else { throw GameRuleError.jobInProgress }
            let workers = state.account.apiaries[ai].bees.filter { $0.assignedStructureID == hiveID }
            guard let terms = GameRules.honeycombOffer(count: hive.honeycombs.count, workers: workers, tutorial: tutorial) else { throw GameRuleError.capacity }
            guard !hive.honeycombs.contains(where: { $0.id == honeycombID }) else { throw GameRuleError.duplicateID }
            try spend(terms.cost, in: &state.account.apiaries[ai])
            let reward = HoneycombState(id: honeycombID, kind: .honey, storage: StorageState(containing: ResourceState(), maximum: ResourceState(honey: 1000)))
            hive.currentConstruction = TimedJobState(startDate: now, duration: terms.duration, endDate: now.addingTimeInterval(terms.duration), reward: reward)
            state.account.apiaries[ai].structures[si].contents = .hive(hive)
        case .claimHoneycomb(let apiaryID, let hiveID, let now):
            let ai = try apiaryIndex(state, apiaryID)
            let si = try structureIndex(state.account.apiaries[ai], hiveID)
            guard case .hive(var hive) = state.account.apiaries[ai].structures[si].contents, let job = hive.currentConstruction else { throw GameRuleError.jobMissing }
            guard job.isComplete(at: now) else { throw GameRuleError.jobIncomplete }
            hive.honeycombs.append(job.reward)
            hive.currentConstruction = nil
            state.account.apiaries[ai].structures[si].maximumAssignedBees += 1
            state.account.apiaries[ai].structures[si].contents = .hive(hive)
        case .advanceTime(let now, let offline):
            try GameSimulation.advance(state: &state, to: now, offline: offline)
        }
    }
}

private extension GameReducer {
    static func apiaryIndex(_ state: GameState, _ id: UUID) throws -> Int {
        guard let index = state.account.apiaries.firstIndex(where: { $0.id == id }) else { throw GameRuleError.missingApiary }
        return index
    }

    static func structureIndex(_ apiary: ApiaryState, _ id: UUID) throws -> Int {
        guard let index = apiary.structures.firstIndex(where: { $0.id == id }) else { throw GameRuleError.missingStructure }
        return index
    }

    static func validateArea(_ area: GridRect, in apiary: ApiaryState, excluding: UUID? = nil) throws {
        guard area.width > 0, area.height > 0, area.x >= -25, area.y >= -25, area.x + area.width <= 25, area.y + area.height <= 25 else { throw GameRuleError.invalidArea }
        guard !apiary.structures.contains(where: { $0.id != excluding && max($0.area.x, area.x) < min($0.area.x + $0.area.width, area.x + area.width) && max($0.area.y, area.y) < min($0.area.y + $0.area.height, area.y + area.height) }) else { throw GameRuleError.overlap }
    }

    static func spend(_ cost: ResourceState, in apiary: inout ApiaryState) throws {
        let indices = apiary.structures.indices.filter { if case .storage = apiary.structures[$0].contents { return true }; return false }
        var total = ResourceState()
        for index in indices { if case .storage(let storage) = apiary.structures[index].contents { total.add(storage.containing) } }
        guard total.covers(cost) else { throw GameRuleError.insufficientResources }
        var remaining = cost
        for index in indices {
            guard case .storage(var storage) = apiary.structures[index].contents else { continue }
            storage.containing.withdraw(&remaining)
            apiary.structures[index].contents = .storage(storage)
        }
    }

    static func collect(in apiary: inout ApiaryState, from index: Int) throws {
        switch apiary.structures[index].contents {
        case .flower(var flower):
            var available = flower.storage.containing
            transfer(&available, in: &apiary, excluding: index)
            flower.storage.containing = available
            apiary.structures[index].contents = .flower(flower)
        case .hive(var hive):
            for i in hive.honeycombs.indices {
                var available = hive.honeycombs[i].storage.containing
                transfer(&available, in: &apiary, excluding: index)
                hive.honeycombs[i].storage.containing = available
            }
            apiary.structures[index].contents = .hive(hive)
        default: throw GameRuleError.missingStructure
        }
    }

    static func transfer(_ available: inout ResourceState, in apiary: inout ApiaryState, excluding index: Int) {
        for i in apiary.structures.indices where i != index {
            guard case .storage(var storage) = apiary.structures[i].contents else { continue }
            storage.containing.fill(&available, cap: storage.maximum)
            apiary.structures[i].contents = .storage(storage)
        }
    }

}
