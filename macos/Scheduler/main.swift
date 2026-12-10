import Foundation

do {
    guard CommandLine.arguments.count == 2, let id = UUID(uuidString: CommandLine.arguments[1]) else {
        throw PlanError("无效的计划标识")
    }
    let store = PlanStore(file: PlanStore.folder.appendingPathComponent(id.uuidString + ".json"))
    try store.runDue(now: Date()) { args in
        let valid = [["charge", "full"], ["charge", "cancel"], ["calibration", "start"]].contains(args)
            || (args.count == 2 && args[0] == "limit" && (10...100).contains(Int(args[1]) ?? 0))
        guard valid else { throw PlanError("无法识别的充电计划动作") }
        _ = try SystemCommand.run(ControlStatus.engine, args)
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
