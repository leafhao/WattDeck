import AppIntents
import Foundation

struct SetChargeLimitIntent: AppIntent {
    static let title: LocalizedStringResource = "设置 WattDeck 充电上限"
    @Parameter(title: "充电上限（%）") var percent: Int
    func perform() async throws -> some IntentResult {
        guard (10...100).contains(percent) else { throw SystemCommand.Failure(errorDescription:"请输入 10 至 100 的整数。") }
        _ = try SystemCommand.run(ControlStatus.engine, ["limit",String(percent)])
        return .result()
    }
}

struct TopUpIntent: AppIntent {
    static let title: LocalizedStringResource = "WattDeck 一次充满"
    func perform() async throws -> some IntentResult {
        _ = try SystemCommand.run(ControlStatus.engine, ["charge","full"])
        return .result()
    }
}

struct CancelTopUpIntent: AppIntent {
    static let title: LocalizedStringResource = "WattDeck 恢复日常限额"
    func perform() async throws -> some IntentResult {
        _ = try SystemCommand.run(ControlStatus.engine, ["charge","cancel"])
        return .result()
    }
}
