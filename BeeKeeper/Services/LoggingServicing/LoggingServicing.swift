import Foundation

enum LogLevel: String, Sendable {
    case debug, info, warning, error
}

enum LogEvent: String, Sendable {
    case audioSessionSetupFailed = "audio.session_setup_failed"
    case startupLoadStarted = "startup.load_started"
    case startupSaveLoaded = "startup.save_loaded"
    case startupNoSave = "startup.no_save"
    case startupLoadFailed = "startup.load_failed"
    case startupFailed = "startup.failed"
    case projectionFailed = "game.projection_failed"
    case eventAccepted = "game.event.accepted"
    case eventRejected = "game.event.rejected"
    case saveInitialCompleted = "save.initial.completed"
    case saveInitialFailed = "save.initial.failed"
    case saveBackgroundExpired = "save.background.expired"
    case saveBackgroundFailed = "save.background.failed"
    case saveCompleted = "save.completed"
    case saveFailed = "save.failed"
}

struct LogEntry: Sendable {
    let level: LogLevel
    let event: LogEvent
    let fields: [String: String]
}

@MainActor
protocol LoggingServicing {
    func log(_ entry: LogEntry)
    func setPlayerID(_ id: UUID?)
}

extension LoggingServicing {
    func log(_ level: LogLevel, _ event: LogEvent, fields: [String: String] = [:]) {
        log(LogEntry(level: level, event: event, fields: fields))
    }
}

struct LoggingContext: Sendable {
    let sessionID: UUID
    let installationID: UUID
    let appVersion: String
    let deviceModel: String
    let systemVersion: String
}
