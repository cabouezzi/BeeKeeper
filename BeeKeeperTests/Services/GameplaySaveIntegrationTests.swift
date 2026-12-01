import XCTest
@testable import BeeKeeper

@MainActor
final class GameplaySaveIntegrationTests: XCTestCase {
    func testStructurePurchaseMoveAndReleaseSurviveReload() async throws {
        let (directory, service) = makeService()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSince1970: 100)
        var state = fundedState(at: now)
        let apiaryID = state.activeApiaryID
        let newID = UUID()
        let placement = GridRect(x: 15, y: 15, width: 1, height: 1)
        let moved = GridRect(x: 20, y: 20, width: 1, height: 1)
        let store = GameStore(saveService: service)
        try store.start(state: state)
        try store.send(.buyStructure(apiaryID: apiaryID, kind: .daisy, id: newID, area: placement, at: now))
        state = try await reload(store, service)
        XCTAssertEqual(state.activeApiary?.structures.first(where: { $0.id == newID })?.area, placement)
        try store.send(.moveStructure(apiaryID: apiaryID, structureID: newID, area: moved))
        state = try await reload(store, service)
        XCTAssertEqual(state.activeApiary?.structures.first(where: { $0.id == newID })?.area, moved)
        let bee = try XCTUnwrap(state.activeApiary?.bees.first)
        let wildCount = try XCTUnwrap(state.activeApiary?.wildBeeCount)
        let releasedGenes = state.activeApiary?.bees.reduce(0) { $0 + $1.genes.count } ?? 0
        try store.send(.assignBee(apiaryID: apiaryID, beeID: bee.id, structureID: newID))
        state = try await reload(store, service)
        XCTAssertEqual(state.activeApiary?.bees.first(where: { $0.id == bee.id })?.assignedStructureID, newID)
        try store.send(.releaseBees(apiaryID: apiaryID))
        state = try await reload(store, service)
        XCTAssertTrue(try XCTUnwrap(state.activeApiary).bees.isEmpty)
        XCTAssertEqual(state.activeApiary?.wildBeeCount, wildCount + Float(releasedGenes))
        XCTAssertGreaterThan(state.activeApiary?.wildGenePool[GeneID(rawValue: "stripesI")] ?? 0, 0)
    }

    func testIncubationAndHoneycombJobsSurviveReloadAndClaim() async throws {
        let (directory, service) = makeService()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSince1970: 100)
        let initial = fundedState(at: now)
        let apiaryID = initial.activeApiaryID
        let incubatorID = try XCTUnwrap(initial.activeApiary?.structures.first(where: { $0.kind == .incubator })?.id)
        let hiveID = try XCTUnwrap(initial.activeApiary?.structures.first(where: { $0.kind == .hive })?.id)
        let beeID = UUID(), combID = UUID()
        let store = GameStore(saveService: service)
        try store.start(state: initial)
        try store.send(.startIncubation(apiaryID: apiaryID, structureID: incubatorID, beeID: beeID, at: now))
        var state = try await reload(store, service)
        guard case .incubator(let pending) = state.activeApiary?.structures.first(where: { $0.id == incubatorID })?.contents,
              let incubation = pending else { return XCTFail("Missing saved incubation") }
        XCTAssertEqual(incubation.reward.id, beeID)
        try store.send(.hatchBee(apiaryID: apiaryID, structureID: incubatorID, name: "New Bee", at: incubation.endDate))
        state = try await reload(store, service)
        XCTAssertEqual(state.activeApiary?.bees.first(where: { $0.id == beeID })?.nickname, "New Bee")
        try store.send(.startHoneycomb(apiaryID: apiaryID, hiveID: hiveID, honeycombID: combID, at: now))
        state = try await reload(store, service)
        guard case .hive(let hive) = state.activeApiary?.structures.first(where: { $0.id == hiveID })?.contents,
              let job = hive.currentConstruction else { return XCTFail("Missing saved honeycomb job") }
        XCTAssertEqual(job.reward.id, combID)
        try store.send(.claimHoneycomb(apiaryID: apiaryID, hiveID: hiveID, at: job.endDate))
        state = try await reload(store, service)
        guard case .hive(let updated) = state.activeApiary?.structures.first(where: { $0.id == hiveID })?.contents else { return XCTFail("Missing hive") }
        XCTAssertTrue(updated.honeycombs.contains(where: { $0.id == combID }))
        XCTAssertNil(updated.currentConstruction)
    }

    func testProductionAndCollectionSurviveReloadWithoutDuplicateProduction() async throws {
        let (directory, service) = makeService()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSince1970: 100)
        let initial = fundedState(at: now)
        let apiaryID = initial.activeApiaryID
        let flowerID = try XCTUnwrap(initial.activeApiary?.structures.first(where: { $0.kind == .daisy })?.id)
        let pollenID = try XCTUnwrap(initial.activeApiary?.structures.first(where: { $0.kind == .pollenStorage })?.id)
        let store = GameStore(saveService: service)
        try store.start(state: initial)
        try store.send(.advanceTime(to: now.addingTimeInterval(4)))
        var state = try await reload(store, service)
        guard case .flower(let flower) = state.activeApiary?.structures.first(where: { $0.id == flowerID })?.contents,
              case .storage(let before) = state.activeApiary?.structures.first(where: { $0.id == pollenID })?.contents else { return XCTFail("Missing storage") }
        XCTAssertGreaterThan(flower.storage.containing.pollen, 0)
        try store.send(.collect(apiaryID: apiaryID, structureID: flowerID))
        state = try await reload(store, service)
        guard case .storage(let after) = state.activeApiary?.structures.first(where: { $0.id == pollenID })?.contents else { return XCTFail("Missing pollen storage") }
        XCTAssertEqual(after.containing.pollen, before.containing.pollen + flower.storage.containing.pollen, accuracy: 0.001)
        let restarted = GameStore(saveService: service)
        try restarted.start(state: state)
        try restarted.send(.advanceTime(to: now.addingTimeInterval(4)))
        let unchanged = try await reload(restarted, service)
        XCTAssertEqual(unchanged, state)
    }

    private func makeService() -> (URL, LocalGameSaveService) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let suite = "BeeKeeperGameplaySaveTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return (directory, LocalGameSaveService(directoryURL: directory, defaults: defaults))
    }

    private func fundedState(at date: Date) -> GameState {
        var state = NewGameState.make(at: date, makeID: UUID.init)
        for index in state.account.apiaries[0].structures.indices {
            guard case .storage(var storage) = state.account.apiaries[0].structures[index].contents else { continue }
            storage.containing = storage.maximum
            if state.account.apiaries[0].structures[index].kind == .pollenStorage { storage.containing.pollen = 5000 }
            state.account.apiaries[0].structures[index].contents = .storage(storage)
        }
        return state
    }

    private func reload(_ store: GameStore, _ service: LocalGameSaveService) async throws -> GameState {
        try await store.flush()
        let saved = try await service.loadGame()
        let state = try XCTUnwrap(saved)
        XCTAssertEqual(state, store.state)
        return state
    }
}
