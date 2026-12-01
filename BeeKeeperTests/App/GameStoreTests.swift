import XCTest
@testable import BeeKeeper

@MainActor
final class GameStoreTests: XCTestCase {
    func testWritesEachEventInOrder() async throws {
        let service = ControlledSaveService()
        let store = GameStore(saveService: service, retryDelay: .milliseconds(10))
        let initial = makeState()
        try store.start(state: initial)
        try store.send(.renameAccount("First"))
        try store.send(.renameAccount("Second"))
        try await waitUntil { service.started.count == 1 }
        XCTAssertEqual(service.started, ["First"])
        XCTAssertEqual(store.state?.account.name, "Second")
        service.resumeFirst()
        try await store.flush()
        XCTAssertEqual(service.started, ["First", "Second"])
        XCTAssertEqual(service.completed, ["First", "Second"])
        XCTAssertEqual(store.saveStatus, .saved(revision: 2))
    }

    func testFailedWriteRetriesBeforeLaterRevision() async throws {
        let service = ControlledSaveService()
        service.failFirst = true
        service.holdFirst = false
        let store = GameStore(saveService: service, retryDelay: .milliseconds(20))
        try store.start(state: makeState())
        try store.send(.renameAccount("First"))
        try store.send(.renameAccount("Second"))
        try await waitUntil { service.started.count >= 3 }
        try await store.flush()
        XCTAssertEqual(service.started, ["First", "First", "Second"])
        XCTAssertEqual(service.completed, ["First", "Second"])
    }

    func testFlushWaitsForCapturedRevisionOnly() async throws {
        let service = ControlledSaveService()
        service.heldNames = ["Second"]
        let store = GameStore(saveService: service)
        try store.start(state: makeState())
        try store.send(.renameAccount("First"))
        try await waitUntil { service.started == ["First"] }

        let target = store.revision
        let flush = Task { try await store.flush(through: target) }
        try store.send(.renameAccount("Second"))
        service.resumeFirst()
        try await waitUntil { service.started == ["First", "Second"] }
        try await flush.value
        XCTAssertEqual(store.savedRevision, 1)
        XCTAssertEqual(service.completed, ["First"])

        service.resume("Second")
        try await store.flush()
        XCTAssertEqual(service.completed, ["First", "Second"])
    }

    func testFlushReportsFailureThenSucceedsAfterRetry() async throws {
        let service = ControlledSaveService()
        service.holdFirst = false
        service.failFirst = true
        let store = GameStore(saveService: service, retryDelay: .milliseconds(100))
        try store.start(state: makeState())
        try store.send(.renameAccount("First"))
        try await waitUntil { store.lastSaveError != nil }

        do {
            try await store.flush()
            XCTFail("Expected the failed save to be reported")
        } catch GameSaveError.missingSave {}

        try await waitUntil { service.completed == ["First"] }
        try await store.flush()
        XCTAssertEqual(service.started, ["First", "First"])
        XCTAssertEqual(store.saveStatus, .saved(revision: 1))
    }

    func testBackgroundExpirationFailsPendingFlush() async throws {
        let service = ControlledSaveService()
        let store = GameStore(saveService: service)
        try store.start(state: makeState())
        try store.send(.renameAccount("First"))
        try await waitUntil { service.started == ["First"] }
        let flush = Task { try await store.flush() }
        await Task.yield()
        store.reportBackgroundExpiration()
        do {
            try await flush.value
            XCTFail("Expected background expiration")
        } catch GameStoreError.backgroundTimeExpired {}
        service.resumeFirst()
    }

    func testTutorialIsNotSavedUntilActivated() async throws {
        let service = ControlledSaveService()
        service.holdFirst = false
        let store = GameStore(saveService: service)
        try store.start(state: makeState(), persistenceEnabled: false)
        try store.send(.renameAccount("Tutorial"))
        XCTAssertTrue(service.started.isEmpty)
        try await store.activatePersistence()
        XCTAssertEqual(service.completed, ["Tutorial"])
    }

    func testFailedTutorialActivationDoesNotRetryOrLeaveTutorial() async throws {
        let service = ControlledSaveService()
        service.holdFirst = false
        service.failFirst = true
        let store = GameStore(saveService: service, retryDelay: .milliseconds(10))
        try store.start(state: makeState(), persistenceEnabled: false)
        do {
            try await store.activatePersistence()
            XCTFail("Expected save failure")
        } catch {}
        XCTAssertTrue(store.isTutorial)
        try store.send(.renameAccount("Changed"))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(service.started.count, 1)
        try await store.activatePersistence()
        XCTAssertFalse(store.isTutorial)
        XCTAssertEqual(service.completed, ["Changed"])
    }

    func testNewEventDoesNotHideSaveFailure() async throws {
        let service = ControlledSaveService()
        service.holdFirst = false
        service.failFirst = true
        let store = GameStore(saveService: service, retryDelay: .seconds(1))
        try store.start(state: makeState())
        try store.send(.renameAccount("First"))
        try await waitUntil { store.lastSaveError != nil }
        let failure = store.saveStatus
        try store.send(.renameAccount("Second"))
        XCTAssertEqual(store.saveStatus, failure)
    }

    private func makeState() -> GameState {
        var nextID = 0
        return NewGameState.make(at: Date(timeIntervalSince1970: 100)) {
            nextID += 1
            return UUID(uuidString: String(format: "00000000-0000-0000-0000-%012x", nextID))!
        }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(3))
        while !condition() && clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }
}

@MainActor
private final class ControlledSaveService: GameSaveServicing {
    var started: [String] = []
    var completed: [String] = []
    var holdFirst = true
    var failFirst = false
    var heldNames: Set<String> = []
    private var suspended: CheckedContinuation<Void, Never>?
    private var suspendedByName: [String: CheckedContinuation<Void, Never>] = [:]

    func loadGame() async throws -> GameState? { nil }
    func saveGame(_ state: GameState) async throws {
        started.append(state.account.name)
        if failFirst {
            failFirst = false
            throw GameSaveError.missingSave
        }
        if holdFirst {
            holdFirst = false
            await withCheckedContinuation { suspended = $0 }
        }
        if heldNames.contains(state.account.name) {
            await withCheckedContinuation { suspendedByName[state.account.name] = $0 }
        }
        completed.append(state.account.name)
    }
    func resumeFirst() { suspended?.resume(); suspended = nil }
    func resume(_ name: String) { suspendedByName.removeValue(forKey: name)?.resume() }
}
