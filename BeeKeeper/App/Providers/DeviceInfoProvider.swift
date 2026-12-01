import Foundation
import UIKit

@MainActor
struct DeviceInfoProvider: DeviceInfoProviding {
    var model: String {
        #if targetEnvironment(simulator)
        if let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return model }
        #endif
        var info = utsname()
        guard uname(&info) == 0 else { return UIDevice.current.model }
        let size = MemoryLayout.size(ofValue: info.machine)
        return withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: size) { String(cString: $0) }
        }
    }

    var systemVersion: String { UIDevice.current.systemVersion }
}
