import XCTest
@testable import BeeKeeper

@MainActor
final class LoggingTests: XCTestCase {
    func testStartupLogsMissingSave() async throws {
        let logger = LoggingSpy()
        let startup = GameStartup(saveService: LoggingTestSaveService(), loggingService: logger)
        let result = try await startup.loadGame()
        XCTAssertNil(result)
        XCTAssertEqual(logger.entries.map(\.event), [.startupLoadStarted, .startupNoSave])
        XCTAssertNil(logger.playerID)
    }

    func testStartupLogsLoadedSaveAndSetsPlayerID() async throws {
        let logger = LoggingSpy()
        let save = LoggingTestSaveService()
        let state = NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init)
        save.state = state
        let result = try await GameStartup(saveService: save, loggingService: logger).loadGame()
        XCTAssertEqual(result, state)
        XCTAssertEqual(logger.entries.map(\.event), [.startupLoadStarted, .startupSaveLoaded])
        XCTAssertEqual(logger.playerID, state.account.id)
    }

    func testStartupLogsFailureAndPreservesError() async throws {
        let logger = LoggingSpy()
        let save = LoggingTestSaveService()
        save.shouldFailLoading = true
        do {
            _ = try await GameStartup(saveService: save, loggingService: logger).loadGame()
            XCTFail("Expected load failure")
        } catch GameSaveError.missingSave {}
        XCTAssertEqual(logger.entries.map(\.event), [.startupLoadStarted, .startupLoadFailed])
        XCTAssertEqual(logger.entries.last?.level, .error)
        XCTAssertEqual(logger.entries.last?.fields["reason"], "missing_save")
    }

    func testSaveRetryIsLoggedWithoutPlayerName() async throws {
        let logger = LoggingSpy()
        let save = LoggingTestSaveService()
        save.shouldFail = true
        let store = GameStore(saveService: save, loggingService: logger, retryDelay: .milliseconds(10))
        let initial = NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init)
        try store.start(state: initial)
        try store.send(.renameAccount("Private player name"))

        try await waitUntil { logger.entries.contains { $0.event == .saveCompleted } }
        XCTAssertEqual(logger.entries.filter { $0.event == .saveFailed }.count, 1)
        XCTAssertEqual(logger.entries.filter { $0.event == .saveCompleted }.count, 1)
        XCTAssertTrue(logger.entries.allSatisfy { entry in
            !entry.event.rawValue.contains("Private player name") && entry.fields.values.allSatisfy { !$0.contains("Private player name") }
        })
    }

    func testRejectedEventIsLoggedWithoutChangingState() throws {
        let logger = LoggingSpy()
        let store = GameStore(saveService: LoggingTestSaveService(), loggingService: logger)
        let initial = NewGameState.make(at: Date(timeIntervalSince1970: 100), makeID: UUID.init)
        try store.start(state: initial)
        XCTAssertThrowsError(try store.send(.renameAccount("  ")))
        XCTAssertEqual(store.state, initial)
        XCTAssertTrue(logger.entries.contains { $0.event == .eventRejected && $0.level == .warning })
        XCTAssertEqual(logger.entries.last?.fields["reason"], "invalidName")
    }

    func testUnstartedStoreLogsRejection() {
        let logger = LoggingSpy()
        let store = GameStore(saveService: LoggingTestSaveService(), loggingService: logger)
        XCTAssertThrowsError(try store.send(.renameAccount("Name")))
        XCTAssertEqual(logger.entries.last?.event, .eventRejected)
        XCTAssertEqual(logger.entries.last?.fields["reason"], "not_started")
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(3))
        while !condition() && clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }
}

@MainActor
private final class LoggingSpy: LoggingServicing {
    private(set) var entries: [LogEntry] = []
    private(set) var playerID: UUID?
    func log(_ entry: LogEntry) { entries.append(entry) }
    func setPlayerID(_ id: UUID?) { playerID = id }
}

@MainActor
private final class LoggingTestSaveService: GameSaveServicing {
    var state: GameState?
    var shouldFail = false
    var shouldFailLoading = false

    func loadGame() async throws -> GameState? {
        if shouldFailLoading { throw GameSaveError.missingSave }
        return state
    }
    func saveGame(_ state: GameState) async throws {
        if shouldFail {
            shouldFail = false
            throw GameSaveError.missingSave
        }
        self.state = state
    }
}
