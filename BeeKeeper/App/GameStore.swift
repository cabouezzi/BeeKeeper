import Foundation
import Observation

enum GameSaveStatus: Equatable {
    case idle
    case saving
    case saved(revision: UInt64)
    case failed(String)
}

@Observable
@MainActor
final class GameStore {
    static var shared: GameStore { AppContainer.shared.gameStore }

    @ObservationIgnored var onStateChange: ((GameState) -> Void)?
    private(set) var state: GameState?
    private(set) var saveStatus: GameSaveStatus = .idle
    private(set) var revision: UInt64 = 0
    private(set) var savedRevision: UInt64 = 0
    var isTutorial: Bool { !persistenceEnabled }
    var lastSaveError: String? {
        if case .failed(let message) = saveStatus { return message }
        return nil
    }

    @ObservationIgnored private let saveService: any GameSaveServicing
    @ObservationIgnored private let loggingService: (any LoggingServicing)?
    @ObservationIgnored private var continuation: AsyncStream<SaveRequest>.Continuation?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var waiters: [SaveWaiter] = []
    @ObservationIgnored private var activationWaiters: [CheckedContinuation<Void, Error>] = []
    @ObservationIgnored private var lastError: Error?
    @ObservationIgnored private var persistenceEnabled = false
    @ObservationIgnored private var activationInProgress = false
    @ObservationIgnored private let retryDelay: Duration

    init(saveService: any GameSaveServicing, loggingService: (any LoggingServicing)? = nil, retryDelay: Duration = .seconds(1)) {
        self.saveService = saveService
        self.loggingService = loggingService
        self.retryDelay = retryDelay
    }

    func start(state: GameState, persistenceEnabled: Bool = true) throws {
        guard worker == nil else { throw GameStoreError.alreadyStarted }
        self.state = state
        self.persistenceEnabled = persistenceEnabled
        let (stream, continuation) = AsyncStream.makeStream(of: SaveRequest.self)
        self.continuation = continuation
        worker = Task { [weak self] in
            for await request in stream {
                guard let self else { return }
                await self.write(request)
            }
        }
    }

    func send(_ event: GameEvent) throws {
        guard !activationInProgress else {
            logRejected(event, error: GameStoreError.activationInProgress)
            throw GameStoreError.activationInProgress
        }
        guard var next = state else {
            logRejected(event, error: GameStoreError.notStarted)
            throw GameStoreError.notStarted
        }
        do {
            try GameReducer.reduce(state: &next, event: event, tutorial: isTutorial)
        } catch {
            logRejected(event, error: error)
            throw error
        }
        state = next
        if persistenceEnabled { enqueue(next) }
        var fields = event.logFields
        fields["event"] = event.logName
        fields["revision"] = String(revision)
        loggingService?.log(event.isTimeAdvance ? .debug : .info, .eventAccepted, fields: fields)
        onStateChange?(next)
    }

    private func logRejected(_ event: GameEvent, error: Error) {
        var fields = logFailureFields(error)
        fields["event"] = event.logName
        loggingService?.log(.warning, .eventRejected, fields: fields)
    }

    func activatePersistence() async throws {
        guard let state else { throw GameStoreError.notStarted }
        guard !persistenceEnabled else { try await flush(); return }
        guard !activationInProgress else { throw GameStoreError.activationInProgress }
        activationInProgress = true
        defer { activationInProgress = false }
        saveStatus = .saving
        do {
            try await saveService.saveGame(state)
            revision += 1
            savedRevision = revision
            persistenceEnabled = true
            loggingService?.setPlayerID(state.account.id)
            loggingService?.log(.info, .saveInitialCompleted, fields: ["revision": String(revision)])
            lastError = nil
            saveStatus = .saved(revision: revision)
            let pending = activationWaiters
            activationWaiters.removeAll()
            pending.forEach { $0.resume() }
        } catch {
            loggingService?.log(.error, .saveInitialFailed, fields: logFailureFields(error))
            lastError = error
            saveStatus = .failed(error.localizedDescription)
            let pending = activationWaiters
            activationWaiters.removeAll()
            pending.forEach { $0.resume(throwing: error) }
            throw error
        }
    }

    func flush() async throws {
        if activationInProgress {
            try await withCheckedThrowingContinuation { activationWaiters.append($0) }
        }
        try await flush(through: revision)
    }

    func flush(through target: UInt64) async throws {
        guard state != nil else { throw GameStoreError.notStarted }
        guard target <= revision else { throw GameStoreError.invalidRevision }
        guard target > savedRevision else { return }
        if let lastError { throw lastError }
        try await withCheckedThrowingContinuation { continuation in
            waiters.append(SaveWaiter(revision: target, continuation: continuation))
        }
    }

    func reportBackgroundExpiration() {
        guard activationInProgress || savedRevision < revision else { return }
        let error = GameStoreError.backgroundTimeExpired
        loggingService?.log(.error, .saveBackgroundExpired, fields: ["revision": String(revision)])
        lastError = error
        saveStatus = .failed(error.localizedDescription)
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.continuation.resume(throwing: error) }
        let activationPending = activationWaiters
        activationWaiters.removeAll()
        activationPending.forEach { $0.resume(throwing: error) }
    }

    private func enqueue(_ state: GameState) {
        revision += 1
        if lastError == nil { saveStatus = .saving }
        continuation?.yield(SaveRequest(revision: revision, state: state))
    }

    private func write(_ request: SaveRequest) async {
        var delay = retryDelay
        while !Task.isCancelled {
            do {
                try await saveService.saveGame(request.state)
                loggingService?.log(.debug, .saveCompleted, fields: ["revision": String(request.revision)])
                savedRevision = request.revision
                lastError = nil
                saveStatus = savedRevision == revision ? .saved(revision: savedRevision) : .saving
                let completed = waiters.filter { $0.revision <= savedRevision }
                waiters.removeAll { $0.revision <= savedRevision }
                completed.forEach { $0.continuation.resume() }
                return
            } catch {
                var fields = logFailureFields(error)
                fields["revision"] = String(request.revision)
                loggingService?.log(.error, .saveFailed, fields: fields)
                lastError = error
                saveStatus = .failed(error.localizedDescription)
                let pending = waiters
                waiters.removeAll()
                pending.forEach { $0.continuation.resume(throwing: error) }
                do { try await Task.sleep(for: delay) } catch { return }
                delay = min(delay * 2, .seconds(30))
            }
        }
    }
}

private extension GameEvent {
    var isTimeAdvance: Bool {
        if case .advanceTime = self { return true }
        return false
    }

    var logFields: [String: String] {
        switch self {
        case .startResearch(let gene, _): ["gene": gene.rawValue]
        case .buyStructure(_, let kind, _, _, _): ["kind": kind.rawValue]
        default: [:]
        }
    }

    var logName: String {
        switch self {
        case .renameAccount: "rename_account"
        case .selectApiary: "select_apiary"
        case .moveStructure: "move_structure"
        case .buyStructure: "buy_structure"
        case .assignBee: "assign_bee"
        case .releaseBees: "release_bees"
        case .collect: "collect"
        case .startResearch: "start_research"
        case .claimResearch: "claim_research"
        case .startIncubation: "start_incubation"
        case .hatchBee: "hatch_bee"
        case .startHoneycomb: "start_honeycomb"
        case .claimHoneycomb: "claim_honeycomb"
        case .advanceTime: "advance_time"
        }
    }
}

enum GameStoreError: LocalizedError {
    case alreadyStarted
    case notStarted
    case activationInProgress
    case backgroundTimeExpired
    case invalidRevision

    var errorDescription: String? {
        switch self {
        case .alreadyStarted: "The game is already running."
        case .notStarted: "The game has not started."
        case .activationInProgress: "The game is starting."
        case .backgroundTimeExpired: "The game could not finish saving in the background."
        case .invalidRevision: "The requested save does not exist."
        }
    }
}

private struct SaveRequest {
    let revision: UInt64
    let state: GameState
}

private struct SaveWaiter {
    let revision: UInt64
    let continuation: CheckedContinuation<Void, Error>
}
