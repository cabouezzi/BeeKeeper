import Foundation
import XCTest
@testable import BeeKeeper

final class GameStateTests: XCTestCase {
    func testTutorialJobsAreFreeButNormalJobsRequireResources() throws {
        let now = Date(timeIntervalSince1970: 100)
        let initial = NewGameState.make(at: now, makeID: UUID.init)
        let apiary = try XCTUnwrap(initial.activeApiary)
        let hive = try XCTUnwrap(apiary.structures.first { $0.kind == .hive })
        let incubator = try XCTUnwrap(apiary.structures.first { $0.kind == .incubator })
        let build = GameEvent.startHoneycomb(apiaryID: apiary.id, hiveID: hive.id, honeycombID: UUID(), at: now)
        let incubate = GameEvent.startIncubation(apiaryID: apiary.id, structureID: incubator.id, beeID: UUID(), at: now)
        var normal = initial
        XCTAssertThrowsError(try GameReducer.reduce(state: &normal, event: build))
        XCTAssertEqual(normal, initial)
        XCTAssertThrowsError(try GameReducer.reduce(state: &normal, event: incubate))
        XCTAssertEqual(normal, initial)

        var tutorial = initial
        try GameReducer.reduce(state: &tutorial, event: build, tutorial: true)
        try GameReducer.reduce(state: &tutorial, event: incubate, tutorial: true)
        guard case .hive(let contents) = tutorial.account.apiaries[0].structures.first(where: { $0.id == hive.id })?.contents else { return XCTFail("Missing hive") }
        XCTAssertEqual(contents.currentConstruction?.duration, 5)
        guard case .incubator(let job) = tutorial.account.apiaries[0].structures.first(where: { $0.id == incubator.id })?.contents else { return XCTFail("Missing incubator") }
        XCTAssertNotNil(job)

        let honeyIndex = try XCTUnwrap(normal.account.apiaries[0].structures.firstIndex { $0.kind == .honeyStorage })
        let pollenIndex = try XCTUnwrap(normal.account.apiaries[0].structures.firstIndex { $0.kind == .pollenStorage })
        let hiveIndex = try XCTUnwrap(normal.account.apiaries[0].structures.firstIndex { $0.id == hive.id })
        normal.account.apiaries[0].structures[honeyIndex].contents = .storage(StorageState(containing: ResourceState(honey: 2000), maximum: ResourceState(honey: 7000)))
        normal.account.apiaries[0].structures[pollenIndex].contents = .storage(StorageState(containing: ResourceState(pollen: 2000), maximum: ResourceState(pollen: 7000)))
        try GameReducer.reduce(state: &normal, event: build)
        try GameReducer.reduce(state: &normal, event: incubate)
        guard case .storage(let honey) = normal.account.apiaries[0].structures[honeyIndex].contents,
              case .storage(let pollen) = normal.account.apiaries[0].structures[pollenIndex].contents,
              case .hive(let normalHive) = normal.account.apiaries[0].structures[hiveIndex].contents else { return XCTFail("Missing structures") }
        XCTAssertEqual(honey.containing.honey, 1050)
        XCTAssertEqual(pollen.containing.pollen, 1500)
        XCTAssertEqual(normalHive.currentConstruction?.duration, 3600)
    }

    func testJobCapacityRejectsWithoutChangingState() throws {
        let now = Date(timeIntervalSince1970: 100)
        var initial = NewGameState.make(at: now, makeID: UUID.init)
        let apiaryID = initial.activeApiaryID
        let hiveIndex = try XCTUnwrap(initial.account.apiaries[0].structures.firstIndex { $0.kind == .hive })
        let incubatorID = try XCTUnwrap(initial.account.apiaries[0].structures.first { $0.kind == .incubator }?.id)
        let hiveID = initial.account.apiaries[0].structures[hiveIndex].id
        let combs = (0..<3).map { _ in HoneycombState(id: UUID(), kind: .honey, storage: StorageState(containing: ResourceState(), maximum: ResourceState(honey: 1000))) }
        initial.account.apiaries[0].structures[hiveIndex].contents = .hive(HiveState(honeycombs: combs, currentConstruction: nil))
        while initial.account.apiaries[0].bees.count < 12 {
            let id = UUID()
            initial.account.apiaries[0].bees.append(BeeState(id: id, nickname: id.uuidString, genes: [], assignedStructureID: nil))
        }
        let build = GameEvent.startHoneycomb(apiaryID: apiaryID, hiveID: hiveID, honeycombID: UUID(), at: now)
        let incubate = GameEvent.startIncubation(apiaryID: apiaryID, structureID: incubatorID, beeID: UUID(), at: now)
        for tutorial in [false, true] {
            var state = initial
            XCTAssertThrowsError(try GameReducer.reduce(state: &state, event: build, tutorial: tutorial))
            XCTAssertEqual(state, initial)
            XCTAssertThrowsError(try GameReducer.reduce(state: &state, event: incubate, tutorial: tutorial))
            XCTAssertEqual(state, initial)
        }
    }

    func testHatchingDoesNotExceedBeeCapacity() throws {
        let now = Date(timeIntervalSince1970: 100)
        var state = NewGameState.make(at: now, makeID: UUID.init)
        let apiaryID = state.activeApiaryID
        let incubatorIndex = try XCTUnwrap(state.account.apiaries[0].structures.firstIndex { $0.kind == .incubator })
        let incubatorID = state.account.apiaries[0].structures[incubatorIndex].id
        while state.account.apiaries[0].bees.count < 12 {
            let id = UUID()
            state.account.apiaries[0].bees.append(BeeState(id: id, nickname: id.uuidString, genes: [], assignedStructureID: nil))
        }
        let reward = BeeState(id: UUID(), nickname: "Future Bee", genes: [], assignedStructureID: nil)
        let job = TimedJobState(startDate: now, duration: 1, endDate: now.addingTimeInterval(1), reward: reward)
        state.account.apiaries[0].structures[incubatorIndex].contents = .incubator(job)
        let before = state

        XCTAssertThrowsError(try GameReducer.reduce(state: &state, event: .hatchBee(apiaryID: apiaryID, structureID: incubatorID, name: "Bee", at: now.addingTimeInterval(2))))
        XCTAssertEqual(state, before)
    }

    func testNewGameStartsWithTutorialApiary() throws {
        let date = Date(timeIntervalSince1970: 100)
        let state = NewGameState.make(at: date, makeID: UUID.init)
        let apiary = try XCTUnwrap(state.activeApiary)
        XCTAssertEqual(apiary.lastSimulatedAt, date)
        XCTAssertEqual(apiary.bees.count, 6)
        XCTAssertEqual(apiary.structures.count, 5)
        let flower = try XCTUnwrap(apiary.structures.first { $0.kind == .daisy })
        XCTAssertEqual(apiary.bees.filter { $0.assignedStructureID == flower.id }.count, 1)
    }

    func testRoundTripKeepsIdentityAndTimedWork() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let apiaryID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let beeID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let hiveID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
        let bee = BeeState(id: beeID, nickname: "Ada", genes: [GeneID(rawValue: "stripesI")], assignedStructureID: hiveID)
        let comb = HoneycombState(id: UUID(), kind: .honey, storage: StorageState(containing: ResourceState(honey: 12), maximum: ResourceState(honey: 1_000)))
        let job = TimedJobState(startDate: start, duration: 60, endDate: start.addingTimeInterval(60), reward: comb)
        let hive = StructureState(id: hiveID, kind: .hive, level: 1, area: GridRect(x: 0, y: 0, width: 2, height: 2), maximumAssignedBees: 1, contents: .hive(HiveState(honeycombs: [], currentConstruction: job)))
        let apiary = ApiaryState(id: apiaryID, lastSimulatedAt: start, wildBeeCount: 1_000, wildGenePool: [:], bees: [bee], structures: [hive])
        let account = AccountState(id: UUID(), name: "The Apiary", apiaries: [apiary], unlockedGenes: [GeneID(rawValue: "stripesI")], activeResearch: nil)
        let state = GameState(account: account, activeApiaryID: apiaryID)

        let data = try JSONEncoder().encode(state)
        let restored = try JSONDecoder().decode(GameState.self, from: data)

        XCTAssertEqual(restored, state)
        XCTAssertEqual(restored.activeApiary?.bees.first?.id, beeID)
        XCTAssertTrue(job.isComplete(at: start.addingTimeInterval(60)))
        XCTAssertFalse(job.isComplete(at: start.addingTimeInterval(59)))
    }

    func testLegacyResearchKeyDecodesAndNewKeyRoundTrips() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let gene = GeneID(rawValue: Gene.furI.rawValue)
        let job = TimedJobState(startDate: start, duration: 60, endDate: start.addingTimeInterval(60), reward: gene)
        let apiary = ApiaryState(id: UUID(), lastSimulatedAt: start, wildBeeCount: 100, wildGenePool: [:], bees: [], structures: [])
        let account = AccountState(id: UUID(), name: "Legacy", apiaries: [apiary], unlockedGenes: [], activeResearch: job)
        let state = GameState(account: account, activeApiaryID: apiary.id)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        var savedAccount = try XCTUnwrap(json["account"] as? [String: Any])
        savedAccount["research"] = savedAccount.removeValue(forKey: "activeResearch")
        json["account"] = savedAccount

        let restored = try JSONDecoder().decode(GameState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored.account.activeResearch, job)

        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(restored)) as? [String: Any])
        let encodedAccount = try XCTUnwrap(encoded["account"] as? [String: Any])
        XCTAssertNotNil(encodedAccount["activeResearch"])
        XCTAssertNil(encodedAccount["research"])
    }

    func testLegacyAccountResearchKeyDecodes() throws {
        let account = Account()
        account.activeResearch = TimedReward(duration: 60, reward: .furI)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(account)) as? [String: Any])
        json["research"] = json.removeValue(forKey: "activeResearch")

        let restored = try JSONDecoder().decode(Account.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored.activeResearch?.reward, .furI)

        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(restored)) as? [String: Any])
        XCTAssertNotNil(encoded["activeResearch"])
        XCTAssertNil(encoded["research"])
    }

    func testResearchSpendsResourcesAndClaimRequiresCompletion() throws {
        let now = Date(timeIntervalSince1970: 100)
        let apiaryID = UUID()
        let storage = StructureState(id: UUID(), kind: .honeyStorage, level: 1, area: GridRect(x: 0, y: 0, width: 1, height: 1), maximumAssignedBees: 0, contents: .storage(StorageState(containing: ResourceState(honey: 1000, pollen: 1000), maximum: ResourceState(honey: 7000, pollen: 7000))))
        let apiary = ApiaryState(id: apiaryID, lastSimulatedAt: now, wildBeeCount: 100, wildGenePool: [:], bees: [], structures: [storage])
        var state = GameState(account: AccountState(id: UUID(), name: "Test", apiaries: [apiary], unlockedGenes: [], activeResearch: nil), activeApiaryID: apiaryID)
        let gene = GeneID(rawValue: "furI")
        try GameReducer.reduce(state: &state, event: .startResearch(gene: gene, at: now))
        guard case .storage(let updated) = state.account.apiaries[0].structures[0].contents else { return XCTFail("Missing storage") }
        XCTAssertEqual(updated.containing.honey, 600)
        XCTAssertEqual(updated.containing.pollen, 500)
        let before = state
        XCTAssertThrowsError(try GameReducer.reduce(state: &state, event: .claimResearch(at: now)))
        XCTAssertEqual(state, before)
        try GameReducer.reduce(state: &state, event: .claimResearch(at: now.addingTimeInterval(3600)))
        XCTAssertTrue(state.account.unlockedGenes.contains(gene))
        XCTAssertNil(state.account.activeResearch)
    }

    func testAssignmentAndPlacementRejectInvalidEventsAtomically() throws {
        let now = Date(timeIntervalSince1970: 100)
        let apiaryID = UUID(), beeID = UUID(), hiveID = UUID()
        let hive = GameRules.makeStructure(kind: .hive, id: hiveID, area: GridRect(x: 0, y: 0, width: 2, height: 2), at: now)
        let bee = BeeState(id: beeID, nickname: "Bee", genes: [], assignedStructureID: nil)
        let apiary = ApiaryState(id: apiaryID, lastSimulatedAt: now, wildBeeCount: 100, wildGenePool: [:], bees: [bee], structures: [hive])
        var state = GameState(account: AccountState(id: UUID(), name: "Test", apiaries: [apiary], unlockedGenes: [], activeResearch: nil), activeApiaryID: apiaryID)
        try GameReducer.reduce(state: &state, event: .assignBee(apiaryID: apiaryID, beeID: beeID, structureID: hiveID))
        XCTAssertEqual(state.account.apiaries[0].bees[0].assignedStructureID, hiveID)
        let before = state
        XCTAssertThrowsError(try GameReducer.reduce(state: &state, event: .assignBee(apiaryID: apiaryID, beeID: beeID, structureID: UUID())))
        XCTAssertEqual(state, before)
        XCTAssertThrowsError(try GameReducer.reduce(state: &state, event: .buyStructure(apiaryID: apiaryID, kind: .daisy, id: UUID(), area: GridRect(x: 0, y: 0, width: 1, height: 1), at: now)))
        XCTAssertEqual(state, before)
    }

    func testTimeAdvancementProducesOnceAndClampsCapacity() throws {
        let now = Date(timeIntervalSince1970: 100)
        let apiaryID = UUID(), flowerID = UUID()
        let flower = GameRules.makeStructure(kind: .daisy, id: flowerID, area: GridRect(x: 0, y: 0, width: 1, height: 1), at: now)
        let bee = BeeState(id: UUID(), nickname: "Bee", genes: [], assignedStructureID: flowerID)
        let apiary = ApiaryState(id: apiaryID, lastSimulatedAt: now, wildBeeCount: 100, wildGenePool: [:], bees: [bee], structures: [flower])
        var state = GameState(account: AccountState(id: UUID(), name: "Test", apiaries: [apiary], unlockedGenes: [], activeResearch: nil), activeApiaryID: apiaryID)
        try GameReducer.reduce(state: &state, event: .advanceTime(to: now.addingTimeInterval(4)))
        guard case .flower(let updated) = state.account.apiaries[0].structures[0].contents else { return XCTFail("Missing flower") }
        XCTAssertEqual(updated.storage.containing.pollen, 2, accuracy: 0.001)
        let first = state
        try GameReducer.reduce(state: &state, event: .advanceTime(to: now.addingTimeInterval(4)))
        XCTAssertEqual(state, first)
        try GameReducer.reduce(state: &state, event: .advanceTime(to: now.addingTimeInterval(10000), offline: true))
        guard case .flower(let full) = state.account.apiaries[0].structures[0].contents else { return XCTFail("Missing flower") }
        XCTAssertEqual(full.storage.containing.pollen, 100)
        let before = state
        XCTAssertThrowsError(try GameReducer.reduce(state: &state, event: .advanceTime(to: now)))
        XCTAssertEqual(state, before)
    }

    func testPollencombProducesBeeBreadWhenFull() throws {
        let now = Date(timeIntervalSince1970: 100)
        let apiaryID = UUID(), hiveID = UUID()
        let comb = HoneycombState(id: UUID(), kind: .pollen, storage: StorageState(containing: ResourceState(pollen: 749), maximum: ResourceState(pollen: 750)))
        let hive = StructureState(id: hiveID, kind: .hive, level: 1, area: GridRect(x: 0, y: 0, width: 2, height: 2), maximumAssignedBees: 1, contents: .hive(HiveState(honeycombs: [comb], currentConstruction: nil)))
        let bee = BeeState(id: UUID(), nickname: "Bee", genes: [], assignedStructureID: hiveID)
        let apiary = ApiaryState(id: apiaryID, lastSimulatedAt: now, wildBeeCount: 100, wildGenePool: [:], bees: [bee], structures: [hive])
        var state = GameState(account: AccountState(id: UUID(), name: "Test", apiaries: [apiary], unlockedGenes: [], activeResearch: nil), activeApiaryID: apiaryID)
        try GameReducer.reduce(state: &state, event: .advanceTime(to: now.addingTimeInterval(4)))
        guard case .hive(let updated) = state.account.apiaries[0].structures[0].contents else { return XCTFail("Missing hive") }
        XCTAssertEqual(updated.honeycombs[0].storage.containing.beeBread, 1)
        XCTAssertEqual(updated.honeycombs[0].storage.containing.pollen, 0)
        try GameReducer.reduce(state: &state, event: .collect(apiaryID: apiaryID, structureID: hiveID))
        guard case .hive(let collected) = state.account.apiaries[0].structures[0].contents else { return XCTFail("Missing hive") }
        XCTAssertEqual(collected.honeycombs[0].storage.containing.beeBread, 1)
    }
}
