import XCTest
@testable import BeeKeeper

@MainActor
final class SaveValidationIntegrationTests: XCTestCase {
    #if targetEnvironment(simulator)
    func testSimulatorTestsDoNotPlayAudio() {
        XCTAssertTrue(SFXManager.audioDisabledForTests)
    }
    #endif

    func testInvalidReferencesAndDuplicatesAreRejectedWithoutChangingFile() async throws {
        let initial = NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init)
        var cases: [(String, GameState)] = []
        var state = initial
        state.account.apiaries.append(state.account.apiaries[0])
        cases.append(("duplicate apiary", state))
        state = initial
        state.activeApiaryID = UUID()
        cases.append(("missing active apiary", state))
        state = initial
        state.account.apiaries[0].bees.append(state.account.apiaries[0].bees[0])
        cases.append(("duplicate bee", state))
        state = initial
        state.account.apiaries[0].structures.append(state.account.apiaries[0].structures[0])
        cases.append(("duplicate structure", state))
        state = initial
        state.account.apiaries[0].bees[0].assignedStructureID = UUID()
        cases.append(("missing assignment", state))
        state = initial
        state.account.apiaries[0].bees[0].assignedStructureID = state.account.apiaries[0].structures.first { $0.kind == .honeyStorage }!.id
        cases.append(("assignment capacity", state))
        state = initial
        state.account.apiaries[0].structures[0].contents = .storage(StorageState(containing: ResourceState(), maximum: ResourceState()))
        cases.append(("mismatched contents", state))

        for (name, invalid) in cases {
            try await assertRejectedAndPreserved(invalid, name: name)
        }
    }

    func testOutOfRangeResourcesCurrentlyLoadWithoutValidation() async throws {
        let initial = NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init)
        let index = try XCTUnwrap(initial.account.apiaries[0].structures.firstIndex { $0.kind == .honeyStorage })
        var cases: [(String, GameState)] = []
        for (name, amount, maximum) in [("negative", Float(-1), Float(7000)), ("over capacity", 7001, 7000), ("negative capacity", 0, -1)] {
            var state = initial
            state.account.apiaries[0].structures[index].contents = .storage(StorageState(containing: ResourceState(honey: amount), maximum: ResourceState(honey: maximum)))
            cases.append((name, state))
        }
        var flower = initial
        let flowerIndex = try XCTUnwrap(flower.account.apiaries[0].structures.firstIndex { $0.kind == .daisy })
        guard case .flower(var flowerState) = flower.account.apiaries[0].structures[flowerIndex].contents else { return XCTFail("Expected flower") }
        flowerState.storage.containing.pollen = 101
        flower.account.apiaries[0].structures[flowerIndex].contents = .flower(flowerState)
        cases.append(("flower over capacity", flower))
        var hive = initial
        let hiveIndex = try XCTUnwrap(hive.account.apiaries[0].structures.firstIndex { $0.kind == .hive })
        let invalidComb = HoneycombState(id: UUID(), kind: .honey, storage: StorageState(containing: ResourceState(honey: 1001), maximum: ResourceState(honey: 1000)))
        hive.account.apiaries[0].structures[hiveIndex].contents = .hive(HiveState(honeycombs: [invalidComb], currentConstruction: nil))
        cases.append(("honeycomb over capacity", hive))
        for (name, keyPath) in [("money", \ResourceState.money), ("pollen", \ResourceState.pollen), ("bee bread", \ResourceState.beeBread)] {
            var state = initial
            var storage = StorageState(containing: ResourceState(), maximum: ResourceState())
            storage.containing[keyPath: keyPath] = 1
            state.account.apiaries[0].structures[index].contents = .storage(storage)
            cases.append(("\(name) over capacity", state))
        }

        for (name, invalid) in cases {
            try await assertAcceptedUnchanged(invalid, name: name)
        }
    }

    private func assertAcceptedUnchanged(_ state: GameState, name: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("GameSave.json")
        let bytes = try JSONEncoder().encode(TestSave(state: state))
        try bytes.write(to: file)
        let service = LocalGameSaveService(directoryURL: directory, defaults: isolatedDefaults())
        let restored = try await service.loadGame()
        XCTAssertEqual(restored, state, name)
        XCTAssertEqual(try Data(contentsOf: file), bytes, name)
    }

    func testLegacyPollencombBeeBreadRemainsReadable() async throws {
        let state = NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init)
        var legacy = state
        let hiveIndex = try XCTUnwrap(legacy.account.apiaries[0].structures.firstIndex { $0.kind == .hive })
        let comb = HoneycombState(id: UUID(), kind: .pollen, storage: StorageState(containing: ResourceState(beeBread: 1), maximum: ResourceState(pollen: 750)))
        legacy.account.apiaries[0].structures[hiveIndex].contents = .hive(HiveState(honeycombs: [comb], currentConstruction: nil))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = LocalGameSaveService(directoryURL: directory, defaults: isolatedDefaults())
        try await service.saveGame(legacy)
        let restored = try await service.loadGame()
        XCTAssertEqual(restored, legacy)
        var decodedLegacy = legacy
        var decodedComb = comb
        decodedComb.kind = .honey
        decodedLegacy.account.apiaries[0].structures[hiveIndex].contents = .hive(HiveState(honeycombs: [decodedComb], currentConstruction: nil))
        try await service.saveGame(decodedLegacy)
        let reloaded = try await service.loadGame()
        XCTAssertEqual(reloaded, decodedLegacy)
    }

    private func assertRejectedAndPreserved(_ state: GameState, name: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("GameSave.json")
        let service = LocalGameSaveService(directoryURL: directory, defaults: isolatedDefaults())
        let valid = NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init)
        try await service.saveGame(valid)
        let original = try Data(contentsOf: file)
        do {
            try await service.saveGame(state)
            XCTFail("Expected save rejection: \(name)")
        } catch GameSaveError.inconsistentSnapshot {
        }
        XCTAssertEqual(try Data(contentsOf: file), original, name)

        let bytes = try JSONEncoder().encode(TestSave(state: state))
        try bytes.write(to: file)
        do {
            _ = try await service.loadGame()
            XCTFail("Expected rejection: \(name)")
        } catch GameSaveError.inconsistentSnapshot {
        }
        XCTAssertEqual(try Data(contentsOf: file), bytes, name)
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "BeeKeeperTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }
}

private struct TestSave: Encodable {
    let version = 3
    let state: GameState
}
