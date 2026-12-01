//
//  GameManager.swift
//  BeeKeeper
//
//  Created by Chaniel Ezzi on 9/10/23.
//

import SceneKit

protocol GameObserver: AnyObject {
    func gameManager(_ account: Account, _ apiary: Apiary, didHatchBee bee: Bee)
    func gameManager(_ account: Account, _ apiary: Apiary, didUpdateResources resources: Resources)
    func gameManager(_ account: Account, _ apiary: Apiary, didReleaseBees bees: [Bee])
    func gameManager(_ account: Account, _ apiary: Apiary, didAddStructure structure: Structure)
    func gameManager(_ account: Account, didSwitchFrom previous: Apiary, to apiary: Apiary)
}

extension GameObserver {
    func gameManager(_ account: Account, _ apiary: Apiary, didAddStructure structure: Structure) {}
    func gameManager(_ account: Account, didSwitchFrom previous: Apiary, to apiary: Apiary) {}
}

enum GameManagerError: LocalizedError {
    case noApiaries
    case unknownApiary

    var errorDescription: String? {
        switch self {
        case .noApiaries: "Saved account has no apiary."
        case .unknownApiary: "Apiary does not belong to the active account."
        }
    }
}

/// Global functionality that represents the user's capabilities and control over the game.
final class GameManager: NSObject {
    static let shared = GameManager()

    var onChange: (() -> Void)?

    func recordChange() {
        onChange?()
    }
    
    private(set) var account: Account
    private(set) var apiary: Apiary
    
    private let gameTicker = GameTicker()
    private var lastCheckpoint = Date()
    
    private override init() {
        account = Account()
        apiary = account.apiaries.first!
        super.init()
        gameTicker.setHandler { [weak self] timer in
            self?.onTick(timer.timeInterval)
        }
        gameTicker.start()
    }
    
    private func onTick(_ seconds: TimeInterval) {
        Task { @MainActor [weak self] in
            guard let self, UIApplication.shared.applicationState == .active, GameStore.shared.state != nil else { return }
            try? GameStore.shared.send(.advanceTime(to: .now))
        
        // TODO: Make formula instead of loop
        
        for _ in 0..<Int(seconds) {
            for structure in apiary.structures {
                if let collector = structure as? (Container & Collector), let resource = collector.resourceTargets().first {
                    if collector.containing[keyPath: resource] > collector.maximum[keyPath: resource] * 0.8 {
                        collector.showResourceBubble {
                            try? GameStore.shared.send(.collect(apiaryID: self.apiary.id, structureID: collector.id))
                        }
                    }
                }
            }
        }
        }
    }
    
    // MARK: - Observer Control
    // TODO: Replace with reactive code
    
    private var observers: [() -> (any GameObserver)?] = []
    
    func addObserver(_ observer: any GameObserver) {
        guard !observers.contains(where: { $0() === observer }) else { return }
        observers.append { [weak observer] in
            return observer
        }
    }
    
    func removeObserver(_ observer: any GameObserver) {
        observers.removeAll { closure in
            guard let other = closure() else { return true }
            return observer === other
        }
    }
    
    private func notifyObservers(_ block: (any GameObserver) -> ()) {
        observers.forEach { closure in
            guard let observer = closure() else { return }
            block(observer)
        }
    }

    func applyProjection(_ state: GameState) throws {
        let initial = account.id != state.account.id
        if initial {
            account.onChange = nil
            account = Account()
            account.id = state.account.id
            account.apiaries = []
        }
        let previousActive = initial ? nil : apiary
        if account.name != state.account.name { account.name = state.account.name }
        account.unlockedGenes = try Set(state.account.unlockedGenes.map { try projectedGene($0) })
        account.activeResearch = try state.account.activeResearch.map { job in
            let reward = try projectedGene(job.reward)
            let result = TimedReward(startDate: job.startDate, duration: job.duration, reward: reward)
            result.endDate = job.endDate
            return result
        }
        var addedBees: [Bee] = []
        var removedBees: [Bee] = []
        var addedStructures: [Structure] = []
        var nextApiaries: [Apiary] = []
        for value in state.account.apiaries {
            let existing = account.apiaries.first { $0.id == value.id }
            let target = existing ?? Apiary()
            if existing == nil {
                target.bees = []
                target.structures = []
                target.id = value.id
            }
            target.onChange = nil
            target.lastOnline = value.lastSimulatedAt
            target.wildBees = value.wildBeeCount
            var genePool: [Gene: Float] = [:]
            for (gene, count) in value.wildGenePool { genePool[try projectedGene(gene)] = count }
            target.wildGenePool = genePool

            let oldBees = target.bees
            var nextStructures: [Structure] = []
            for structure in value.structures {
                let current = target.structures.first { $0.id == structure.id }
                let node = current ?? makeStructure(structure.kind)
                node.id = structure.id
                try project(structure, onto: node)
                if current == nil {
                    node.position.x = Float(structure.area.x) + Float(structure.area.width) / 2
                    node.position.z = Float(structure.area.y) + Float(structure.area.height) / 2
                }
                nextStructures.append(node)
                if current == nil && previousActive === target { addedStructures.append(node) }
            }
            for old in target.structures where !nextStructures.contains(where: { $0 === old }) {
                old.removeFromParentNode()
            }
            target.structures = nextStructures

            var nextBees: [Bee] = []
            for bee in value.bees {
                let current = oldBees.first { $0.id == bee.id }
                let genes = try Set(bee.genes.map { try projectedGene($0) })
                let node = current ?? Bee(genes)
                node.id = bee.id
                if node.nickname != bee.nickname { node.setNickname(bee.nickname) }
                nextBees.append(node)
                if current == nil && previousActive === target { addedBees.append(node) }
            }
            if previousActive === target {
                removedBees += oldBees.filter { old in !nextBees.contains(where: { $0 === old }) }
            }
            for bee in oldBees where !value.bees.contains(where: { $0.id == bee.id && $0.assignedStructureID == bee.producerAssignmentId }) {
                try? bee.assign(to: nil)
            }
            target.bees = nextBees
            for (index, bee) in value.bees.enumerated() {
                if let id = bee.assignedStructureID, nextBees[index].producerAssignmentId != id {
                    guard let structure = nextStructures.first(where: { $0.id == id }) else { throw GameManagerError.unknownApiary }
                    try nextBees[index].assign(to: structure)
                }
            }
            nextApiaries.append(target)
        }
        guard let selected = nextApiaries.first(where: { $0.id == state.activeApiaryID }) else { throw GameManagerError.unknownApiary }
        account.apiaries = nextApiaries
        apiary = selected
        if let previousActive, previousActive !== selected {
            notifyObservers { $0.gameManager(account, didSwitchFrom: previousActive, to: selected) }
        }
        if !initial && previousActive === selected {
            for structure in addedStructures { notifyObservers { $0.gameManager(account, selected, didAddStructure: structure) } }
            for bee in addedBees { notifyObservers { $0.gameManager(account, selected, didHatchBee: bee) } }
            if !removedBees.isEmpty { notifyObservers { $0.gameManager(account, selected, didReleaseBees: removedBees) } }
            notifyObservers { $0.gameManager(account, selected, didUpdateResources: getAllResources()) }
        }
    }

    private func projectedGene(_ id: GeneID) throws -> Gene {
        guard let gene = Gene(rawValue: id.rawValue) else { throw GameRuleError.invalidGene }
        return gene
    }

    private func makeStructure(_ kind: StructureKind) -> Structure {
        switch kind {
        case .hive: Hive()
        case .incubator: Incubator()
        case .honeyStorage: HoneyStorage()
        case .pollenStorage: PollenStorage()
        case .daisy: Daisy()
        case .lavender: Lavender()
        case .rose: Rose()
        }
    }

    private func project(_ value: StructureState, onto node: Structure) throws {
        let changedArea = node.area.x != value.area.x || node.area.y != value.area.y || node.area.width != value.area.width || node.area.height != value.area.height
        if changedArea {
            node.area = DiscreteRect(x: value.area.x, y: value.area.y, width: value.area.width, height: value.area.height)
            node.position.x = Float(value.area.x) + Float(value.area.width) / 2
            node.position.z = Float(value.area.y) + Float(value.area.height) / 2
        }
        node.level = value.level
        node.maximumAssignedBees = value.maximumAssignedBees
        switch value.contents {
        case .storage(let storage):
            guard let node = node as? Container else { throw GameRuleError.missingStructure }
            node.maximum = resources(storage.maximum)
            node.containing = resources(storage.containing)
            (node as? HoneyStorage)?.updateFiller()
            (node as? PollenStorage)?.updateJars()
        case .flower(let flower):
            guard let node = node as? Flower else { throw GameRuleError.missingStructure }
            node.datePlanted = flower.datePlanted
            node.lifespan = flower.lifespan
            node.maximum = resources(flower.storage.maximum)
            node.containing = resources(flower.storage.containing)
        case .incubator(let job):
            guard let node = node as? Incubator else { throw GameRuleError.missingStructure }
            if let job, let existing = node.currentIncubation, existing.reward.id == job.reward.id {
                existing.reward.setNickname(job.reward.nickname)
                existing.endDate = job.endDate
            } else {
            node.currentIncubation = try job.map { job in
                let genes = try Set(job.reward.genes.map { try projectedGene($0) })
                let bee = Bee(genes)
                bee.id = job.reward.id
                bee.setNickname(job.reward.nickname)
                let result = TimedReward(startDate: job.startDate, duration: job.duration, reward: bee)
                result.endDate = job.endDate
                return result
            }
            }
        case .hive(let value):
            guard let node = node as? Hive else { throw GameRuleError.missingStructure }
            var next: [Honeycomb] = []
            for (index, value) in value.honeycombs.enumerated() {
                let current = node.honeycombs.first { $0.id == value.id }
                let comb = current ?? (value.kind == .pollen ? Pollencomb(hive: node) : Honeycomb(hive: node))
                comb.id = value.id
                comb.hive = node
                comb.containing = resources(value.storage.containing)
                comb.maximum = resources(value.storage.maximum)
                if current == nil {
                    node.addChildNode(comb)
                    comb.position.y = (comb.geometry?.height ?? 0) * 0.7
                    comb.position.z = Float(index - 1) * (node.geometry?.depth ?? 0) / 4
                }
                next.append(comb)
            }
            for old in node.honeycombs where !next.contains(where: { $0 === old }) { old.removeFromParentNode() }
            node.honeycombs = next
            if let job = value.currentConstruction, let existing = node.currentConstruction, existing.reward.id == job.reward.id {
                existing.endDate = job.endDate
                existing.reward.containing = resources(job.reward.storage.containing)
                existing.reward.maximum = resources(job.reward.storage.maximum)
            } else {
            node.currentConstruction = value.currentConstruction.map { job in
                let comb: Honeycomb = job.reward.kind == .pollen ? Pollencomb(hive: node) : Honeycomb(hive: node)
                comb.id = job.reward.id
                comb.containing = resources(job.reward.storage.containing)
                comb.maximum = resources(job.reward.storage.maximum)
                let result = TimedReward(startDate: job.startDate, duration: job.duration, reward: comb)
                result.endDate = job.endDate
                return result
            }
            }
        }
    }

    private func resources(_ value: ResourceState) -> Resources {
        Resources(money: value.money, honey: value.honey, pollen: value.pollen, beeBread: value.beeBread)
    }
    
    // MARK: - Account-Dependent
    
    func changeAccount(to account: Account) throws {
        guard let firstApiary = account.apiaries.first else { throw GameManagerError.noApiaries }
        // Tear down here
        gameTicker.stop()
        self.account.onChange = nil
        self.account = account
        try changeApiary(firstApiary)
        bindAccount()
        gameTicker.start()
        recordChange()
    }

    private func bindAccount() {
        account.onChange = { [weak self] in
            self?.reconcileActiveApiary()
            self?.recordChange()
        }
    }

    private func reconcileActiveApiary() {
        guard !account.apiaries.contains(where: { $0 === apiary }),
              let replacement = account.apiaries.first else { return }
        try? changeApiary(replacement)
    }
    
    func unlockGene(_ gene: Gene) {
        account.unlockedGenes.insert(gene)
        recordChange()
    }
    
    // MARK: - Apiary-Dependent
    
    func changeApiary(_ apiary: Apiary) throws {
        guard account.apiaries.contains(where: { $0 === apiary }) else {
            throw GameManagerError.unknownApiary
        }
        // Save last online data
        if self.apiary !== apiary {
            self.apiary.lastOnline = .now
        }
        
        // Simulate time passing for the new apiary
        self.apiary = apiary
        let timePassed = Date().timeIntervalSince(apiary.lastOnline)
        for bee in apiary.bees {
            guard let collector = bee.producerAssignment as? (Collector & Container) else { continue }
            var production = bee.production.multiplying(Float(timePassed)).multiplying(0.7)
            try? collector.fill(&production)
        }
        
        // Set new apiary
        apiary.lastOnline = .now
        recordChange()
    }
    
    /// Calculates the resources contained in all containers.
    func getAllResources() -> Resources {
        let total = apiary.structures
            .compactMap({ $0 is Collector ? nil : $0 as? Container })
            .reduce(Resources(), { $0.adding($1.containing) })
        return total
    }
    
    /// Calculates the maximum resources that all containers can collectively hold.
    func getMaximumResources() -> Resources {
        let total = apiary.structures
            .compactMap({ $0 is Collector ? nil : $0 as? Container })
            .reduce(Resources(), { $0.adding($1.maximum) })
        return total
    }
    
    /// Removes resources from the apiary. Should be mainly called from the shop.
    ///
    /// - throws: ``ContainerError``
    func remove(_ cost: Resources) throws {
        guard getAllResources().canAfford(cost) else { throw ContainerError.containerInsufficient }
        var resources = cost
        for structure in apiary.structures {
            guard let storage = structure as? Container, !(storage is Collector) else { continue }
            if storage.containing.canAfford(resources) {
                // Single storage covers the cost
                try! storage.remove(resources)
                notifyObservers({ $0.gameManager(account, apiary, didUpdateResources: getAllResources()) })
                recordChange()
                return
            } else {
                // Remove as much contents as can
                resources = resources.subtracting(storage.containing)
                try! storage.remove(storage.containing)
            }
        }
        
        notifyObservers({ $0.gameManager(account, apiary, didUpdateResources: getAllResources()) })
        recordChange()
    }
    
    /// Transfers resources from a ``Collector`` and stores them into an available storage .
    func collect(from collector: some Collector) {
        for storage in apiary.structures.compactMap({ $0 is Collector ? nil : $0 as? Container }) {
            do {
                try collector.transfer(to: storage)
            } catch {
                ErrorReporter.show(error)
            }
        }
        notifyObservers({ $0.gameManager(account, apiary, didUpdateResources: getAllResources()) })
        recordChange()
    }
    
    /// Adds a new bee to the apiary.
    ///
    /// - throws: ``ApiaryError``
    func hatchBee(_ bee: Bee) throws {
        try apiary.addBee(bee)
        
        notifyObservers({ $0.gameManager(account, apiary, didHatchBee: bee) })
        recordChange()
    }
    
    func releaseBees() {
        do {
            let bees = try apiary.releaseAllBees()
            notifyObservers({ $0.gameManager(account, apiary, didReleaseBees: bees) })
            recordChange()
        } catch {
            ErrorReporter.show(error)
        }
    }
    
    /// Adds a new structure to the apiary.
    ///
    /// - throws: ``ApiaryError``
    func addStructure<T: Structure>(_ structure: T) throws {
        try apiary.addStructure(structure)
        recordChange()
    }
    
    func getIncubationCost() -> Resources {
        GamePricing.incubationCost(beeCount: apiary.bees.count, tutorial: SettingsManager.shared.isFirstLogin)
    }

    func getIncubationTime() -> TimeInterval {
        GameRules.incubationDuration(beeCount: apiary.bees.count, unlockedGeneCount: account.unlockedGenes.count)
    }

    func getHoneycombBuildCost(_ hive: Hive) -> Resources {
        honeycombTerms(hive).cost
    }

    func getHoneycombBuildTime(_ hive: Hive) -> TimeInterval {
        honeycombTerms(hive).duration
    }

    private func honeycombTerms(_ hive: Hive) -> (cost: Resources, duration: TimeInterval) {
        let workers = hive.assignedBees.map { bee in
            BeeState(id: bee.id, nickname: bee.nickname,
                     genes: Set(bee.genetics.map { GeneID(rawValue: $0.rawValue) }),
                     assignedStructureID: bee.producerAssignmentId)
        }
        return GamePricing.honeycombTerms(count: hive.honeycombs.count, workers: workers,
                                           tutorial: SettingsManager.shared.isFirstLogin)
    }
}

enum GamePricing {
    static var unavailable: Resources {
        Resources(money: .infinity, honey: .infinity, pollen: .infinity, beeBread: .infinity)
    }

    static func incubationCost(beeCount: Int, tutorial: Bool) -> Resources {
        guard let cost = GameRules.incubationOffer(count: beeCount, tutorial: tutorial) else { return unavailable }
        return resources(cost)
    }

    static func honeycombTerms(count: Int, workers: [BeeState], tutorial: Bool) -> (cost: Resources, duration: TimeInterval) {
        guard let terms = GameRules.honeycombOffer(count: count, workers: workers, tutorial: tutorial) else { return (unavailable, .infinity) }
        return (resources(terms.cost), terms.duration)
    }

    private static func resources(_ value: ResourceState) -> Resources {
        Resources(money: value.money, honey: value.honey, pollen: value.pollen, beeBread: value.beeBread)
    }
}
