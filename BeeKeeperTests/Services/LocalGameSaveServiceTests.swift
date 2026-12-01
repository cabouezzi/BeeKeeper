import XCTest
@testable import BeeKeeper

@MainActor
final class LocalGameSaveServiceTests: XCTestCase {
    func testStoreWritesInOrderAndReloadsTheLatestState() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = isolatedService(directory)
        let gate = DiskSaveGate(service: service)
        let store = GameStore(saveService: gate)
        try store.start(state: NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init))

        try store.send(.renameAccount("First"))
        try await waitUntil { gate.started == ["First"] }
        try store.send(.renameAccount("Second"))
        XCTAssertEqual(gate.started, ["First"])
        gate.releaseFirst()
        try await store.flush()

        XCTAssertEqual(gate.started, ["First", "Second"])
        let reloaded = try await isolatedService(directory).loadGame()
        XCTAssertEqual(reloaded, store.state)
        XCTAssertEqual(reloaded?.account.name, "Second")
    }

    func testStoreReloadPreservesMultipleApiariesResearchAndJobs() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var state = NewGameState.make(at: now, makeID: UUID.init)
        let second = NewGameState.make(at: now, makeID: UUID.init).account.apiaries[0]
        state.account.apiaries.append(second)
        state.account.unlockedGenes = [GeneID(rawValue: "furI")]
        state.account.activeResearch = TimedJobState(startDate: now, duration: 3600, endDate: now.addingTimeInterval(3600), reward: GeneID(rawValue: "furII"))

        let apiaryID = state.account.apiaries[0].id
        let hiveIndex = try XCTUnwrap(state.account.apiaries[0].structures.firstIndex { $0.kind == .hive })
        let hiveID = state.account.apiaries[0].structures[hiveIndex].id
        let incubatorIndex = try XCTUnwrap(state.account.apiaries[0].structures.firstIndex { $0.kind == .incubator })
        let storageIndex = try XCTUnwrap(state.account.apiaries[0].structures.firstIndex { $0.kind == .honeyStorage })
        let comb = HoneycombState(id: UUID(), kind: .honey, storage: StorageState(containing: ResourceState(honey: 25), maximum: ResourceState(honey: 1000)))
        let construction = TimedJobState(startDate: now, duration: 50, endDate: now.addingTimeInterval(50), reward: comb)
        state.account.apiaries[0].structures[hiveIndex].contents = .hive(HiveState(honeycombs: [], currentConstruction: construction))
        let reward = BeeState(id: UUID(), nickname: "Future Bee", genes: [GeneID(rawValue: "furI")], assignedStructureID: nil)
        let incubation = TimedJobState(startDate: now, duration: 60, endDate: now.addingTimeInterval(60), reward: reward)
        state.account.apiaries[0].structures[incubatorIndex].contents = .incubator(incubation)
        state.account.apiaries[0].structures[storageIndex].contents = .storage(StorageState(containing: ResourceState(honey: 321), maximum: ResourceState(honey: 7000)))

        let service = isolatedService(directory)
        let store = GameStore(saveService: service)
        try store.start(state: state)
        try store.send(.assignBee(apiaryID: apiaryID, beeID: state.account.apiaries[0].bees[1].id, structureID: hiveID))
        try store.send(.selectApiary(second.id))
        try store.send(.renameAccount("Bee Haven"))
        try await store.flush()

        let saved = try await service.loadGame()
        let reloaded = try XCTUnwrap(saved)
        XCTAssertEqual(reloaded, store.state)
        XCTAssertEqual(reloaded.activeApiaryID, second.id)
        XCTAssertEqual(reloaded.account.activeResearch?.reward, GeneID(rawValue: "furII"))
        XCTAssertEqual(reloaded.account.apiaries[0].bees[1].assignedStructureID, hiveID)
        XCTAssertEqual(reloaded.account.apiaries[0].structures[hiveIndex].contents, .hive(HiveState(honeycombs: [], currentConstruction: construction)))
        XCTAssertEqual(reloaded.account.apiaries[0].structures[incubatorIndex].contents, .incubator(incubation))
    }

    func testTutorialOnlyCreatesSaveOnCompletion() async throws {
        let directory = temporaryDirectory()
        let suiteName = "BeeKeeperTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suiteName)
        }
        let service = LocalGameSaveService(directoryURL: directory, defaults: defaults)
        let store = GameStore(saveService: service)
        try store.start(state: NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init), persistenceEnabled: false)
        try store.send(.renameAccount("Tutorial"))
        let beforeCompletion = try await service.loadGame()
        XCTAssertNil(beforeCompletion)
        try await store.activatePersistence()
        let reloaded = try await service.loadGame()
        XCTAssertEqual(reloaded, store.state)
    }

    func testCanonicalStateRoundTrip() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = isolatedService(directory)
        var state = try LegacyStateAdapter.snapshot(account: Account())
        state.account.name = "Saved"
        try await service.saveGame(state)
        let loaded = try await isolatedService(directory).loadGame()
        XCTAssertEqual(loaded, state)
    }

    func testFrozenVersionThreeSaveSurvivesAnUpdateAndResave() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("GameSave.json")
        try Data(frozenVersionThreeSave.utf8).write(to: file)

        let service = isolatedService(directory)
        let saved = try await service.loadGame()
        let loaded = try XCTUnwrap(saved)
        XCTAssertEqual(loaded.account.id.uuidString, "00000000-0000-0000-0000-000000000001")
        XCTAssertEqual(loaded.account.name, "Saved Apiary")
        XCTAssertEqual(loaded.activeApiaryID.uuidString, "00000000-0000-0000-0000-000000000002")
        XCTAssertEqual(loaded.account.activeResearch?.reward, GeneID(rawValue: "furII"))
        XCTAssertEqual(loaded.account.apiaries[0].wildBeeCount, 42)
        XCTAssertEqual(loaded.account.apiaries[0].bees[0].assignedStructureID?.uuidString, "00000000-0000-0000-0000-000000000003")
        guard case .storage(let storage) = loaded.account.apiaries[0].structures[0].contents else {
            return XCTFail("Expected saved storage")
        }
        XCTAssertEqual(storage.containing.honey, 321)
        let structures = loaded.account.apiaries[0].structures
        guard case .hive(let hive) = structures[1].contents,
              case .incubator(let incubation) = structures[2].contents,
              case .flower(let flower) = structures[3].contents,
              case .storage(let pollenStorage) = structures[4].contents else {
            return XCTFail("Expected all saved structure types")
        }
        XCTAssertEqual(hive.honeycombs.first?.storage.containing.honey, 25)
        XCTAssertEqual(hive.currentConstruction?.reward.kind, .pollen)
        XCTAssertEqual(incubation?.reward.nickname, "Future Bee")
        XCTAssertEqual(flower.storage.containing.pollen, 8)
        XCTAssertEqual(pollenStorage.containing.pollen, 456)

        try await service.saveGame(loaded)
        let reloaded = try await isolatedService(directory).loadGame()
        XCTAssertEqual(reloaded, loaded)
    }

    func testFrozenVersionOneAccountMigratesAndResaves() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suiteName = "BeeKeeperTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("false".utf8), forKey: "first-login")
        let payload = Data(frozenLegacyAccount.utf8).base64EncodedString()
        let envelope = #"{"version":1,"account":"\#(payload)"}"#
        try Data(envelope.utf8).write(to: directory.appendingPathComponent("GameSave.json"))

        let service = LocalGameSaveService(directoryURL: directory, defaults: defaults)
        let saved = try await service.loadGame()
        let state = try XCTUnwrap(saved)
        XCTAssertEqual(state.account.id.uuidString, "00000000-0000-0000-0000-000000000001")
        XCTAssertEqual(state.account.name, "Legacy Keeper")
        XCTAssertEqual(state.activeApiaryID.uuidString, "00000000-0000-0000-0000-000000000002")
        XCTAssertEqual(state.account.apiaries[0].wildBeeCount, 37)
        XCTAssertEqual(state.account.activeResearch?.reward.rawValue, "furII")
        try await service.saveGame(state)
        let reloaded = try await service.loadGame()
        XCTAssertEqual(reloaded, state)
    }

    func testFrozenVersionTwoSnapshotMigratesAndResaves() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let snapshot = Data(frozenVersionTwoSnapshot.utf8).base64EncodedString()
        let account = Data(frozenLegacyAccount.utf8).base64EncodedString()
        let envelope = #"{"version":2,"account":"\#(account)","snapshot":"\#(snapshot)"}"#
        try Data(envelope.utf8).write(to: directory.appendingPathComponent("GameSave.json"))

        let service = isolatedService(directory)
        let saved = try await service.loadGame()
        let state = try XCTUnwrap(saved)
        XCTAssertEqual(state.account.id.uuidString, "00000000-0000-0000-0000-000000000001")
        XCTAssertEqual(state.account.name, "Legacy Keeper")
        XCTAssertEqual(state.account.activeResearch?.reward.rawValue, "furII")
        XCTAssertEqual(state.account.apiaries[0].wildBeeCount, 37)
        try await service.saveGame(state)
        let reloaded = try await service.loadGame()
        XCTAssertEqual(reloaded, state)
    }

    func testInvalidStateCannotOverwriteLastValidSave() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = isolatedService(directory)
        let state = NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init)
        try await service.saveGame(state)
        let url = directory.appendingPathComponent("GameSave.json")
        let previous = try Data(contentsOf: url)
        var invalid = state
        invalid.activeApiaryID = UUID()

        do {
            try await service.saveGame(invalid)
            XCTFail("Expected invalid state to fail")
        } catch GameSaveError.inconsistentSnapshot {}
        XCTAssertEqual(try Data(contentsOf: url), previous)
        let loaded = try await service.loadGame()
        XCTAssertEqual(loaded, state)
    }

    func testResearchCostAndCompletionSurviveSeparateLaunches() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let apiaryID = UUID()
        let storage = StructureState(id: UUID(), kind: .honeyStorage, level: 1,
            area: GridRect(x: 0, y: 0, width: 1, height: 1), maximumAssignedBees: 0,
            contents: .storage(StorageState(containing: ResourceState(honey: 1000, pollen: 1000),
                                            maximum: ResourceState(honey: 7000, pollen: 7000))))
        let apiary = ApiaryState(id: apiaryID, lastSimulatedAt: now, wildBeeCount: 100,
                                 wildGenePool: [:], bees: [], structures: [storage])
        let initial = GameState(account: AccountState(id: UUID(), name: "Research", apiaries: [apiary],
                                unlockedGenes: [], activeResearch: nil), activeApiaryID: apiaryID)
        let gene = GeneID(rawValue: "furI")
        let firstStore = GameStore(saveService: isolatedService(directory))
        try firstStore.start(state: initial)
        try firstStore.send(.startResearch(gene: gene, at: now))
        try await firstStore.flush()

        let saved = try await isolatedService(directory).loadGame()
        let active = try XCTUnwrap(saved)
        XCTAssertEqual(active.account.activeResearch?.reward, gene)
        guard case .storage(let remaining) = active.account.apiaries[0].structures[0].contents else {
            return XCTFail("Expected storage")
        }
        XCTAssertEqual(remaining.containing.honey, 600)
        XCTAssertEqual(remaining.containing.pollen, 500)

        let secondStore = GameStore(saveService: isolatedService(directory))
        try secondStore.start(state: active)
        try secondStore.send(.claimResearch(at: now.addingTimeInterval(3600)))
        try await secondStore.flush()
        let completed = try await isolatedService(directory).loadGame()
        XCTAssertNil(completed?.account.activeResearch)
        XCTAssertTrue(completed?.account.unlockedGenes.contains(gene) == true)
        XCTAssertEqual(completed, secondStore.state)
    }

    func testFileWriteFailurePreservesSaveAndRetryWritesLatestState() async throws {
        let directory = temporaryDirectory()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let service = isolatedService(directory)
        let initial = NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init)
        try await service.saveGame(initial)
        let suiteName = "BeeKeeperTests.\(directory.lastPathComponent)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let legacy = Data("legacy account".utf8)
        defaults.set(legacy, forKey: "account")
        let url = directory.appendingPathComponent("GameSave.json")
        let previous = try Data(contentsOf: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        let store = GameStore(saveService: service, retryDelay: .milliseconds(100))
        try store.start(state: initial)
        try store.send(.renameAccount("After failure"))
        try await waitUntil { store.lastSaveError != nil }
        XCTAssertEqual(try Data(contentsOf: url), previous)
        XCTAssertEqual(defaults.data(forKey: "account"), legacy)
        let loaded = try await isolatedService(directory).loadGame()
        XCTAssertEqual(loaded, initial)

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try await waitUntil { store.savedRevision == store.revision }
        try await store.flush()
        let reloaded = try await isolatedService(directory).loadGame()
        XCTAssertEqual(reloaded, store.state)
        XCTAssertEqual(reloaded?.account.name, "After failure")
        XCTAssertNil(defaults.data(forKey: "account"))
    }

    func testLegacySnapshotMigratesAndPreservesResearch() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let account = Account()
        account.activeResearch = TimedReward(duration: 60, reward: .furI)
        let state = try LegacyStateAdapter.snapshot(account: account)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        var accountJSON = try XCTUnwrap(object["account"] as? [String: Any])
        accountJSON["research"] = accountJSON.removeValue(forKey: "activeResearch")
        accountJSON["isTutorialComplete"] = true
        object["account"] = accountJSON
        let snapshot = try JSONSerialization.data(withJSONObject: object)
        let envelope = GameSaveEnvelope(account: try JSONEncoder().encode(account), snapshot: snapshot)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(envelope).write(to: directory.appendingPathComponent("GameSave.json"))
        let service = isolatedService(directory)
        let loaded = try await service.loadGame()
        XCTAssertEqual(loaded, state)
        try await service.saveGame(try XCTUnwrap(loaded))
        let migratedData = try Data(contentsOf: directory.appendingPathComponent("GameSave.json"))
        let migrated = try XCTUnwrap(JSONSerialization.jsonObject(with: migratedData) as? [String: Any])
        XCTAssertEqual(migrated["version"] as? Int, 3)
        let reloaded = try await isolatedService(directory).loadGame()
        XCTAssertEqual(reloaded, state)
    }

    func testLegacyAccountUsesInjectedTutorialFlag() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let suiteName = "BeeKeeperTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let account = Account()
        defaults.set(try JSONEncoder().encode(account), forKey: "account")
        defaults.set(try JSONEncoder().encode(true), forKey: "first-login")
        let service = LocalGameSaveService(directoryURL: directory, defaults: defaults)
        let unfinished = try await service.loadGame()
        XCTAssertNil(unfinished)
        defaults.set(try JSONEncoder().encode(false), forKey: "first-login")
        let completed = try await service.loadGame()
        XCTAssertEqual(completed?.account.id, account.id)
    }

    func testIncompleteLegacyTutorialDoesNotOverwriteSave() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let account = Account()
        let state = try LegacyStateAdapter.snapshot(account: account)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        var accountJSON = try XCTUnwrap(object["account"] as? [String: Any])
        accountJSON["isTutorialComplete"] = false
        object["account"] = accountJSON
        let envelope = GameSaveEnvelope(account: try JSONEncoder().encode(account), snapshot: try JSONSerialization.data(withJSONObject: object))
        let data = try JSONEncoder().encode(envelope)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("GameSave.json")
        try data.write(to: url)
        let loaded = try await isolatedService(directory).loadGame()
        XCTAssertNil(loaded)
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    func testUnsupportedVersionDoesNotOverwriteSave() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("GameSave.json")
        let data = Data(#"{"version":99}"#.utf8)
        try data.write(to: url)
        do {
            _ = try await isolatedService(directory).loadGame()
            XCTFail("Expected unsupported version")
        } catch GameSaveError.unsupportedVersion(let version) {
            XCTAssertEqual(version, 99)
        }
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    func testCorruptFileIsReportedAndPreserved() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("GameSave.json")
        let data = Data("{ broken json".utf8)
        try data.write(to: url)
        do {
            _ = try await isolatedService(directory).loadGame()
            XCTFail("Expected corrupt save to fail")
        } catch is DecodingError {}
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    func testInvalidLegacySnapshotIsReportedAndPreserved() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let account = Account()
        var state = try LegacyStateAdapter.snapshot(account: account)
        state.activeApiaryID = UUID()
        let envelope = GameSaveEnvelope(account: try JSONEncoder().encode(account), snapshot: try JSONEncoder().encode(state))
        let data = try JSONEncoder().encode(envelope)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("GameSave.json")
        try data.write(to: url)
        do {
            _ = try await isolatedService(directory).loadGame()
            XCTFail("Expected invalid snapshot")
        } catch GameSaveError.inconsistentSnapshot {}
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    func testMalformedIncompleteTutorialIsReportedAndPreserved() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let account = Account()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(LegacyStateAdapter.snapshot(account: account))) as? [String: Any])
        var accountJSON = try XCTUnwrap(object["account"] as? [String: Any])
        accountJSON["isTutorialComplete"] = false
        accountJSON.removeValue(forKey: "apiaries")
        object["account"] = accountJSON
        let envelope = GameSaveEnvelope(account: try JSONEncoder().encode(account), snapshot: try JSONSerialization.data(withJSONObject: object))
        let data = try JSONEncoder().encode(envelope)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("GameSave.json")
        try data.write(to: url)
        do {
            _ = try await isolatedService(directory).loadGame()
            XCTFail("Expected malformed snapshot")
        } catch is DecodingError {}
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    private func isolatedService(_ directory: URL) -> LocalGameSaveService {
        let suiteName = "BeeKeeperTests.\(directory.lastPathComponent)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        return LocalGameSaveService(directoryURL: directory, defaults: defaults)
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(3))
        while !condition() && clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        guard condition() else { throw TestTimeout() }
    }

    private let frozenLegacyAccount = #"""
    {"id":"00000000-0000-0000-0000-000000000001","name":"Legacy Keeper",
     "apiaries":[{"id":"00000000-0000-0000-0000-000000000002","lastOnline":100,
     "wildBees":37,"wildGenePool":[],"wrappers":[]}],"unlockedGenes":["furI"],
     "research":{"startDate":100,"duration":60,"endDate":160,"reward":"furII"}}
    """#

    private let frozenVersionTwoSnapshot = #"""
    {"activeApiaryID":"00000000-0000-0000-0000-000000000002",
     "account":{"id":"00000000-0000-0000-0000-000000000001","name":"Legacy Keeper",
     "unlockedGenes":["furI"],"isTutorialComplete":true,
     "research":{"startDate":100,"duration":60,"endDate":160,"reward":"furII"},
     "apiaries":[{"id":"00000000-0000-0000-0000-000000000002","lastSimulatedAt":100,
     "wildBeeCount":37,"wildGenePool":[],"bees":[],"structures":[]}]}}
    """#

    private let frozenVersionThreeSave = #"""
    {
      "version": 3,
      "state": {
        "activeApiaryID": "00000000-0000-0000-0000-000000000002",
        "account": {
          "id": "00000000-0000-0000-0000-000000000001",
          "name": "Saved Apiary",
          "unlockedGenes": ["furI"],
          "activeResearch": {"startDate": 100, "duration": 60, "endDate": 160, "reward": "furII"},
          "apiaries": [{
            "id": "00000000-0000-0000-0000-000000000002",
            "lastSimulatedAt": 100,
            "wildBeeCount": 42,
            "wildGenePool": ["furI", 3],
            "bees": [{"id": "00000000-0000-0000-0000-000000000004", "nickname": "Buzz", "genes": ["furI"], "assignedStructureID": "00000000-0000-0000-0000-000000000003"}],
            "structures": [{
              "id": "00000000-0000-0000-0000-000000000003",
              "kind": "honeyStorage", "level": 1,
              "area": {"x": 0, "y": 0, "width": 3, "height": 3},
              "maximumAssignedBees": 1,
              "contents": {"storage": {"_0": {
                "containing": {"money": 0, "honey": 321, "pollen": 0, "beeBread": 0},
                "maximum": {"money": 0, "honey": 7000, "pollen": 0, "beeBread": 0}
              }}}
            },{
              "id":"00000000-0000-0000-0000-000000000005","kind":"hive","level":1,
              "area":{"x":4,"y":0,"width":2,"height":2},"maximumAssignedBees":2,
              "contents":{"hive":{"_0":{
                "honeycombs":[{"id":"00000000-0000-0000-0000-000000000006","kind":"honey",
                  "storage":{"containing":{"money":0,"honey":25,"pollen":0,"beeBread":0},
                    "maximum":{"money":0,"honey":1000,"pollen":0,"beeBread":0}}}],
                "currentConstruction":{"startDate":100,"duration":60,"endDate":160,
                  "reward":{"id":"00000000-0000-0000-0000-000000000007","kind":"pollen",
                    "storage":{"containing":{"money":0,"honey":0,"pollen":0,"beeBread":0},
                      "maximum":{"money":0,"honey":0,"pollen":1000,"beeBread":0}}}}
              }}}
            },{
              "id":"00000000-0000-0000-0000-000000000008","kind":"incubator","level":1,
              "area":{"x":7,"y":0,"width":2,"height":2},"maximumAssignedBees":0,
              "contents":{"incubator":{"_0":{"startDate":100,"duration":60,"endDate":160,
                "reward":{"id":"00000000-0000-0000-0000-000000000009","nickname":"Future Bee","genes":["furI"]}}}}
            },{
              "id":"00000000-0000-0000-0000-000000000010","kind":"daisy","level":1,
              "area":{"x":10,"y":0,"width":1,"height":1},"maximumAssignedBees":1,
              "contents":{"flower":{"_0":{"datePlanted":100,"lifespan":3600,
                "storage":{"containing":{"money":0,"honey":0,"pollen":8,"beeBread":0},
                  "maximum":{"money":0,"honey":0,"pollen":100,"beeBread":0}}}}}
            },{
              "id":"00000000-0000-0000-0000-000000000011","kind":"pollenStorage","level":1,
              "area":{"x":12,"y":0,"width":2,"height":2},"maximumAssignedBees":0,
              "contents":{"storage":{"_0":{
                "containing":{"money":0,"honey":0,"pollen":456,"beeBread":0},
                "maximum":{"money":0,"honey":0,"pollen":7000,"beeBread":0}}}}
            }]
          }]
        }
      }
    }
    """#
}

private struct TestTimeout: Error {}

@MainActor
private final class DiskSaveGate: GameSaveServicing {
    private let service: LocalGameSaveService
    private var firstWrite: CheckedContinuation<Void, Never>?
    private(set) var started: [String] = []

    init(service: LocalGameSaveService) { self.service = service }

    func loadGame() async throws -> GameState? { try await service.loadGame() }

    func saveGame(_ state: GameState) async throws {
        started.append(state.account.name)
        if started.count == 1 {
            await withCheckedContinuation { firstWrite = $0 }
        }
        try await service.saveGame(state)
    }

    func releaseFirst() { firstWrite?.resume(); firstWrite = nil }
}
