import Foundation
import UIKit

@MainActor
final class AppContainer {
    static let shared = AppContainer()

    let saveService: any GameSaveServicing
    let loggingService: any LoggingServicing
    lazy var gameStore = GameStore(saveService: saveService, loggingService: loggingService)
    lazy var startup = GameStartup(saveService: saveService, loggingService: loggingService)

    init(saveService: any GameSaveServicing, loggingService: any LoggingServicing) {
        self.saveService = saveService
        self.loggingService = loggingService
    }

    private convenience init() {
        let defaults = UserDefaults.standard
        let key = "logging.installationID"
        let installationID = defaults.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(installationID.uuidString, forKey: key)
        let deviceInfo: any DeviceInfoProviding = DeviceInfoProvider()
        let context = LoggingContext(
            sessionID: UUID(), installationID: installationID,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            deviceModel: deviceInfo.model,
            systemVersion: deviceInfo.systemVersion
        )
        self.init(saveService: LocalGameSaveService(), loggingService: LoggingService(context: context))
    }
}

@MainActor
final class GameStartup {
    private let saveService: any GameSaveServicing
    private let loggingService: any LoggingServicing

    init(saveService: any GameSaveServicing, loggingService: any LoggingServicing) {
        self.saveService = saveService
        self.loggingService = loggingService
    }

    func loadGame() async throws -> GameState? {
        let start = ContinuousClock.now
        loggingService.log(.info, .startupLoadStarted)
        do {
            let state = try await saveService.loadGame()
            let elapsed = start.duration(to: .now).components
            let milliseconds = elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000
            loggingService.setPlayerID(state?.account.id)
            loggingService.log(.info, state == nil ? .startupNoSave : .startupSaveLoaded, fields: ["duration_ms": String(milliseconds)])
            return state
        } catch {
            loggingService.log(.error, .startupLoadFailed, fields: logFailureFields(error))
            throw error
        }
    }
}

func logFailureFields(_ error: Error) -> [String: String] {
    var fields = ["error_type": String(reflecting: type(of: error))]
    if let error = error as? GameSaveError {
        switch error {
        case .missingSave: fields["reason"] = "missing_save"
        case .unsupportedVersion: fields["reason"] = "unsupported_version"
        case .inconsistentSnapshot: fields["reason"] = "inconsistent_snapshot"
        }
    } else if error is DecodingError {
        fields["reason"] = "invalid_format"
    } else if let error = error as? GameRuleError {
        fields["reason"] = String(describing: error)
    } else if let error = error as? GameStoreError {
        switch error {
        case .alreadyStarted: fields["reason"] = "already_started"
        case .notStarted: fields["reason"] = "not_started"
        case .activationInProgress: fields["reason"] = "activation_in_progress"
        case .backgroundTimeExpired: fields["reason"] = "background_time_expired"
        case .invalidRevision: fields["reason"] = "invalid_revision"
        }
    } else {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain || error.domain == NSPOSIXErrorDomain {
            fields["error_domain"] = error.domain
            fields["error_code"] = String(error.code)
        }
    }
    return fields
}
