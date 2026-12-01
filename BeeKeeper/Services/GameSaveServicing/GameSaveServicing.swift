import Foundation

@MainActor
protocol GameSaveServicing {
    func loadGame() async throws -> GameState?
    func saveGame(_ state: GameState) async throws
}

enum GameSaveError: LocalizedError {
    case missingSave
    case unsupportedVersion(Int)
    case inconsistentSnapshot

    var errorDescription: String? {
        switch self {
        case .missingSave:
            return "No saved account exists."
        case .unsupportedVersion(let version):
            return "Save version \(version) is not supported."
        case .inconsistentSnapshot:
            return "Game state does not match its account."
        }
    }
}
