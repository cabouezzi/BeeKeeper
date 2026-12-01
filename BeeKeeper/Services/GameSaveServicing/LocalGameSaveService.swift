import Foundation

@MainActor
final class LocalGameSaveService: GameSaveServicing {
    private let store: GameSaveFileStore
    private let defaults: UserDefaults
    private let legacyKey = "account"

    init(directoryURL: URL? = nil, defaults: UserDefaults = .standard) {
        let directory = directoryURL ?? FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0].appendingPathComponent("BeeKeeper", isDirectory: true)

        store = GameSaveFileStore(url: directory.appendingPathComponent("GameSave.json"))
        self.defaults = defaults
    }

    func loadGame() async throws -> GameState? {
        if let data = try await store.read() {
            let header = try JSONDecoder().decode(SaveVersion.self, from: data)
            guard (1...3).contains(header.version) else {
                throw GameSaveError.unsupportedVersion(header.version)
            }
            if header.version == 3 {
                let state = try JSONDecoder().decode(CanonicalSave.self, from: data).state
                try validate(state)
                return state
            }
            let legacy = try JSONDecoder().decode(GameSaveEnvelope.self, from: data)
            if let snapshot = legacy.snapshot {
                _ = try JSONDecoder().decode(Account.self, from: legacy.account)
                let state = try JSONDecoder().decode(GameState.self, from: snapshot)
                try validate(state)
                let raw = try JSONSerialization.jsonObject(with: snapshot) as? [String: Any]
                let account = raw?["account"] as? [String: Any]
                if account?["isTutorialComplete"] as? Bool == false { return nil }
                return state
            }
            let account = try JSONDecoder().decode(Account.self, from: legacy.account)
            guard legacyTutorialComplete else { return nil }
            let state = try LegacyStateAdapter.snapshot(account: account)
            try validate(state)
            return state
        }
        guard let legacyData = defaults.data(forKey: legacyKey) else { return nil }
        let account = try JSONDecoder().decode(Account.self, from: legacyData)
        guard legacyTutorialComplete else { return nil }
        let state = try LegacyStateAdapter.snapshot(account: account)
        try validate(state)
        return state
    }

    private var legacyTutorialComplete: Bool {
        guard let data = defaults.data(forKey: "first-login"),
              let isFirstLogin = try? JSONDecoder().decode(Bool.self, from: data) else { return false }
        return !isFirstLogin
    }

    private func validate(_ state: GameState) throws {
        let apiaries = state.account.apiaries
        guard Set(apiaries.map(\.id)).count == apiaries.count,
              apiaries.contains(where: { $0.id == state.activeApiaryID }) else {
            throw GameSaveError.inconsistentSnapshot
        }
        for apiary in apiaries {
            guard Set(apiary.bees.map(\.id)).count == apiary.bees.count,
                  Set(apiary.structures.map(\.id)).count == apiary.structures.count else {
                throw GameSaveError.inconsistentSnapshot
            }
            for bee in apiary.bees {
                if let id = bee.assignedStructureID,
                   !apiary.structures.contains(where: { $0.id == id }) {
                    throw GameSaveError.inconsistentSnapshot
                }
            }
            for structure in apiary.structures {
                let assigned = apiary.bees.filter { $0.assignedStructureID == structure.id }.count
                guard assigned <= structure.maximumAssignedBees else {
                    throw GameSaveError.inconsistentSnapshot
                }
                switch (structure.kind, structure.contents) {
                case (.hive, .hive), (.incubator, .incubator),
                     (.honeyStorage, .storage), (.pollenStorage, .storage),
                     (.daisy, .flower), (.lavender, .flower), (.rose, .flower):
                    break
                default:
                    throw GameSaveError.inconsistentSnapshot
                }
            }
        }
    }

    func saveGame(_ state: GameState) async throws {
        try validate(state)
        try await store.write(state)
        defaults.removeObject(forKey: legacyKey)
    }


}

private actor GameSaveFileStore {
    private let url: URL

    init(url: URL) {
        self.url = url
    }

    func read() throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch {
            let fileError = error as NSError
            if fileError.domain == NSCocoaErrorDomain && fileError.code == CocoaError.fileReadNoSuchFile.rawValue {
                return nil
            }
            throw error
        }
    }

    func write(_ state: GameState) throws {
        let data = try JSONEncoder().encode(CanonicalSave(state: state))
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }
}

private struct SaveVersion: Decodable {
    let version: Int
}

private struct CanonicalSave: Codable {
    let version = 3
    let state: GameState
}
