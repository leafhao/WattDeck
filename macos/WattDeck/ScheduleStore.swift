import Foundation
import Darwin

enum PlanFrequency: String, Codable, CaseIterable {
    case once = "仅一次", daily = "每天", weekly = "每周", monthly = "每月"
}

struct PlanRule: Codable {
    let frequency: PlanFrequency
    let hour, minute, weekday, day: Int

    func next(after date: Date, calendar: Calendar = .current) -> Date? {
        guard frequency != .once else { return nil }
        var c = DateComponents()
        c.hour = hour
        c.minute = minute
        c.second = 0
        if frequency == .weekly { c.weekday = weekday }
        if frequency == .monthly { c.day = day }
        // A 31st-only plan skips months with fewer days.
        return calendar.nextDate(after: date, matching: c, matchingPolicy: .strict)
    }

    var description: String {
        switch frequency {
        case .weekly: return ["周日","周一","周二","周三","周四","周五","周六"][weekday - 1]
        case .monthly: return "每月 \(day) 日"
        default: return frequency.rawValue
        }
    }
}

struct PlanEvent: Codable {
    let time: Date
    var result: String
}

struct PlanRecord: Codable {
    var rule: PlanRule
    let arguments: [String]
    var next: Date?
    var postponed = false
    var events: [PlanEvent] = []

    mutating func record(_ result: String, at time: Date) {
        events.insert(PlanEvent(time: time, result: result), at: 0)
        events = Array(events.prefix(20))
    }
    mutating func advance(after time: Date) {
        next = rule.next(after: time)
        postponed = false
    }
    mutating func adjust(postpone: Bool, now: Date) throws {
        guard let due = next, due > now else { throw PlanError("计划已到期，请刷新后重试。") }
        if postpone {
            guard !postponed else { throw PlanError("本次计划已推迟。") }
            next = due.addingTimeInterval(3600)
            postponed = true
            record("本次推迟 1 小时", at: now)
        } else {
            advance(after: due)
            record("已跳过本次", at: now)
        }
    }
}

struct PlanError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct PlanStore {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WattDeck/Plans")
    let file: URL

    func read() throws -> PlanRecord {
        try JSONDecoder().decode(PlanRecord.self, from: Data(contentsOf: file))
    }
    func save(_ plan: PlanRecord) throws {
        try JSONEncoder().encode(plan).write(to: file, options: .atomic)
    }
    func locked<T>(_ body: () throws -> T) throws -> T {
        let fd = open(file.appendingPathExtension("lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return try body()
    }
    func runDue(now: Date, execute: ([String]) throws -> Void) throws {
        try locked {
            var plan = try read()
            guard let due = plan.next, due <= now else { return }
            // Claim the occurrence first. An interrupted command must not rerun after login.
            plan.advance(after: now)
            plan.record("已派发，执行结果待确认", at: now)
            try save(plan)
            do {
                try execute(plan.arguments)
                plan.events[0].result = "已执行"
            } catch { plan.events[0].result = "失败：" + error.localizedDescription }
            try save(plan)
        }
    }
}
