import Foundation

@main
struct ScheduleCheck {
    static func main() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let iso = ISO8601DateFormatter()
        func date(_ value: String) -> Date { iso.date(from: value)! }
        let monthly = PlanRule(frequency: .monthly, hour: 9, minute: 30, weekday: 1, day: 31)
        precondition(monthly.next(after: date("2027-01-31T09:30:00Z"), calendar: utc) == date("2027-03-31T09:30:00Z"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = PlanStore(file: folder.appendingPathComponent("plan.json"))
        let due = date("2027-03-31T09:30:00Z")
        let once = PlanRule(frequency: .once, hour: 9, minute: 30, weekday: 1, day: 31)
        var plan = PlanRecord(rule: once, arguments: ["limit","80"], next: due)
        try plan.adjust(postpone: true, now: due.addingTimeInterval(-1))
        do {
            try plan.adjust(postpone: true, now: due.addingTimeInterval(-1))
            fatalError("accepted a second postponement")
        } catch is PlanError {}
        try db.save(plan)
        var runs = 0
        try db.runDue(now: due) { _ in fatalError("ran at original time") }
        let later = due.addingTimeInterval(3600)
        for _ in 0..<2 { try db.runDue(now: later) { args in precondition(args == ["limit","80"]); runs += 1 } }
        let finished = try db.read()
        precondition(runs == 1 && finished.next == nil && finished.events.first?.result == "已执行")
        var weekly = PlanRecord(rule: PlanRule(frequency: .weekly, hour: 9, minute: 30, weekday: 4, day: 1), arguments: ["charge","full"], next: due)
        try weekly.adjust(postpone: false, now: due.addingTimeInterval(-1))
        precondition(weekly.next! > due && weekly.events.first?.result == "已跳过本次")
        try db.save(weekly)
        let late = due.addingTimeInterval(40 * 86400)
        try db.runDue(now: late) { _ in throw PlanError("测试故障") }
        let result = try db.read()
        precondition(result.events.first?.result == "失败：测试故障" && result.next! > late)
        print("计划跨月、跳过、推迟、补执行、错误记录及重复触发检查通过")
    }
}
