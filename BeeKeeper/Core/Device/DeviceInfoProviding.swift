import Foundation

@MainActor
protocol DeviceInfoProviding {
    var model: String { get }
    var systemVersion: String { get }
}
