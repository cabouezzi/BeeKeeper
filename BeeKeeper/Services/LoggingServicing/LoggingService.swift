import Foundation
import OSLog

@MainActor
final class LoggingService: LoggingServicing {
    private let logger: Logger
    private let context: LoggingContext
    private let now: () -> Date
    private var playerID: UUID?

    init(context: LoggingContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        self.logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeeKeeper", category: "game")
    }

    func setPlayerID(_ id: UUID?) {
        playerID = id
    }

    func log(_ entry: LogEntry) {
        var fields = entry.fields
        fields["timestamp"] = now().ISO8601Format()
        fields["session_id"] = context.sessionID.uuidString
        fields["installation_id"] = context.installationID.uuidString
        fields["app_version"] = context.appVersion
        fields["device_model"] = context.deviceModel
        fields["os_version"] = context.systemVersion
        if let playerID { fields["player_id"] = playerID.uuidString }
        let publicKeys: Set<String> = ["timestamp", "app_version", "device_model", "os_version", "event", "revision", "error_type", "error_domain", "error_code", "reason", "duration_ms", "kind", "gene"]
        let publicDetails = fields.filter { publicKeys.contains($0.key) }.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        let privateDetails = fields.filter { !publicKeys.contains($0.key) }.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        let event = entry.event.rawValue
        switch entry.level {
        case .debug: logger.debug("\(event, privacy: .public) \(publicDetails, privacy: .public) \(privateDetails, privacy: .private)")
        case .info: logger.info("\(event, privacy: .public) \(publicDetails, privacy: .public) \(privateDetails, privacy: .private)")
        case .warning: logger.warning("\(event, privacy: .public) \(publicDetails, privacy: .public) \(privateDetails, privacy: .private)")
        case .error: logger.error("\(event, privacy: .public) \(publicDetails, privacy: .public) \(privateDetails, privacy: .private)")
        }
    }
}
