import AppKit
import Foundation

struct ControlStatus: Decodable {
    static let engine = "/Library/Application Support/WattDeck/Engine/engine"
    struct Capabilities: Decodable {
        let chargeControlMode: String
        let chargingControl, sleepHooks, magSafeLED, adapterControl, calibration: Bool
        let supportedLimits: [Int]?
    }
    struct Configuration: Decodable {
        let limit, lowerLimitDelta: Int
        let adapterMode, preventIdleSleep, disableChargingPreSleep: Bool
        let controlMagSafeLED: String
        let chargeOnceTarget: Int?
        let preDisableLimit: Int?
        let preventSleepOnAdapterDisable: Bool?
        let disableUntil: String?

        var restoreTime: String? {
            guard let disableUntil else { return nil }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions.insert(.withFractionalSeconds)
            let date = formatter.date(from: disableUntil) ?? ISO8601DateFormatter().date(from: disableUntil)
            return date?.formatted(date: .abbreviated, time: .shortened) ?? disableUntil
        }
    }
    struct Calibration: Decodable {
        let phase: String
        let paused, canPause, canCancel: Bool
    }
    struct Thermal: Decodable { let threshold: Int; let holding: Bool }
    let thermal: Thermal?
    let capabilities: Capabilities
    let configuration: Configuration
    let calibration: Calibration?
}

enum SystemCommand {
    struct Failure: LocalizedError { let errorDescription: String? }
    static func run(_ executable: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard p.terminationStatus == 0 else {
            throw Failure(errorDescription: message.isEmpty ? "操作失败，退出码 \(p.terminationStatus)" : message)
        }
        return message
    }
}

enum SupplyState: String, CaseIterable {
    case charging = "接电充电", holding = "接电保持", wiredDrain = "接电放电", battery = "电池供电", unknown = "状态未知"
    var symbol: String {
        switch self {
        case .charging: return "bolt.fill"
        case .holding: return "pause.fill"
        case .wiredDrain: return "arrow.down"
        case .battery: return ""
        case .unknown: return "questionmark"
        }
    }
}
