import AppIntents
import Foundation

private func runChargeCommand(_ arguments: [String]) throws {
    #if arch(arm64)
    _ = try SystemCommand.run(ControlStatus.engine, arguments)
    #else
    throw SystemCommand.Failure(errorDescription: "充电控制需要 Apple Silicon MacBook。")
    #endif
}

struct SetChargeLimitIntent: AppIntent {
    static let title: LocalizedStringResource = "设置 WattDeck 充电上限"
    @Parameter(title: "充电上限（%）") var percent: Int
    func perform() async throws -> some IntentResult {
        guard (10...100).contains(percent) else { throw SystemCommand.Failure(errorDescription:"请输入 10 至 100 的整数。") }
        try runChargeCommand(["limit",String(percent)])
        return .result()
    }
}

struct TopUpIntent: AppIntent {
    static let title: LocalizedStringResource = "WattDeck 一次充满"
    func perform() async throws -> some IntentResult {
        try runChargeCommand(["charge","full"])
        return .result()
    }
}

struct CancelTopUpIntent: AppIntent {
    static let title: LocalizedStringResource = "WattDeck 恢复日常限额"
    func perform() async throws -> some IntentResult {
        try runChargeCommand(["charge","cancel"])
        return .result()
    }
}

struct BatteryLevelIntent: AppIntent {
    static let title: LocalizedStringResource = "读取 WattDeck 电量百分比"
    func perform() async throws -> some IntentResult & ReturnsValue<Int> {
        guard let level = try Reading.fetch().percent else { throw MonitorError.unavailable }
        return .result(value: level)
    }
}

struct BatteryTemperatureIntent: AppIntent {
    static let title: LocalizedStringResource = "读取 WattDeck 电池温度（摄氏度）"
    func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        guard let temperature = try Reading.fetch().temperature else { throw MonitorError.unavailable }
        return .result(value: temperature)
    }
}

struct SupplyStateIntent: AppIntent {
    static let title: LocalizedStringResource = "读取 WattDeck 供电状态"
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        return .result(value: try Reading.fetch().supply.rawValue)
    }
}
