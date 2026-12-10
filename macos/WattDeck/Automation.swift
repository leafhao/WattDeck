import SwiftUI

struct TimedPolicy: Identifiable {
    let file: URL
    let id: String
    var plan: PlanRecord
    let legacy: Bool
    var title: String {
        switch plan.arguments.first {
        case "charge": return plan.arguments.last == "full" ? "一次充满" : "结束临时充电"
        case "calibration": return "开始校准"
        default: return "设置上限 \(plan.arguments.last ?? "")%"
        }
    }
}

enum TaskLibrary {
    static let prefix = "io.github.leafhao.WattDeck.task."
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
    static var domain: String { "gui/\(getuid())" }
    static var helper: String { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/wattdeck-schedule").path }

    static func store(_ id: String) -> PlanStore {
        PlanStore(file: PlanStore.folder.appendingPathComponent(id + ".json"))
    }

    static func list() throws -> [TimedPolicy] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return [] }
        return try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).compactMap { file in
            let name = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "plist", name.hasPrefix(prefix),
                  let uuid = UUID(uuidString: String(name.dropFirst(prefix.count))) else { return nil }
            let id = uuid.uuidString
            let data = try Data(contentsOf: file)
            guard let spec = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  spec["Label"] as? String == name, let args = spec["ProgramArguments"] as? [String] else { return nil }
            if args.last == id, args.first.map({ URL(fileURLWithPath: $0).lastPathComponent }) == "wattdeck-schedule" {
                return TimedPolicy(file: file, id: id, plan: try store(id).read(), legacy: false)
            }
            guard args.first == ControlStatus.engine, let c = spec["StartCalendarInterval"] as? [String: Int],
                  let h = c["Hour"], let m = c["Minute"], (0..<24).contains(h), (0..<60).contains(m),
                  (0...7).contains(c["Weekday"] ?? 0) else { return nil }
            let rule = PlanRule(frequency: c["Weekday"] == nil ? .daily : .weekly, hour: h, minute: m,
                                weekday: (c["Weekday"] ?? 0) % 7 + 1, day: 1)
            let plan = PlanRecord(rule: rule, arguments: Array(args.dropFirst()), next: rule.next(after: Date()))
            return TimedPolicy(file: file, id: id, plan: plan, legacy: true)
        }.sorted { ($0.plan.next ?? .distantFuture) < ($1.plan.next ?? .distantFuture) }
    }

    private static func register(_ job: TimedPolicy) throws {
        guard FileManager.default.isExecutableFile(atPath: helper) else { throw PlanError("找不到 WattDeck 计划执行程序。") }
        for dir in [folder, PlanStore.folder] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        let rule = job.plan.rule
        // Two calendar triggers cover the original time and a one-hour postponement.
        // RunAtLoad also checks for an occurrence missed while logged out.
        let triggers = [rule.hour, (rule.hour + 1) % 24].map { ["Hour": $0, "Minute": rule.minute] }
        let spec: [String: Any] = ["Label": prefix + job.id, "ProgramArguments": [helper, job.id],
                                   "StartCalendarInterval": triggers, "RunAtLoad": true]
        let data = try PropertyListSerialization.data(fromPropertyList: spec, format: .xml, options: 0)
        try store(job.id).save(job.plan)
        do {
            try data.write(to: job.file, options: .atomic)
            _ = try SystemCommand.run("/bin/launchctl", ["bootstrap", domain, job.file.path])
        } catch {
            try? FileManager.default.removeItem(at: job.file)
            try? FileManager.default.removeItem(at: store(job.id).file)
            throw error
        }
    }

    static func create(_ plan: PlanRecord) throws {
        let id = UUID().uuidString
        let file = folder.appendingPathComponent(prefix + id + ".plist")
        try register(TimedPolicy(file: file, id: id, plan: plan, legacy: false))
    }

    private static func unload(_ job: TimedPolicy) throws -> Bool {
        let target = domain + "/" + prefix + job.id
        guard (try? SystemCommand.run("/bin/launchctl", ["print", target])) != nil else { return false }
        _ = try SystemCommand.run("/bin/launchctl", ["bootout", target])
        return true
    }

    static func adjust(_ job: TimedPolicy, postpone: Bool) throws {
        if job.legacy {
            var updated = job
            try updated.plan.adjust(postpone: postpone, now: Date())
            let old = try Data(contentsOf: job.file)
            let wasLoaded = try unload(job)
            do { try register(updated) }
            catch {
                try old.write(to: job.file, options: .atomic)
                if wasLoaded { _ = try SystemCommand.run("/bin/launchctl", ["bootstrap", domain, job.file.path]) }
                throw error
            }
        } else {
            let db = store(job.id)
            try db.locked {
                var plan = try db.read()
                try plan.adjust(postpone: postpone, now: Date())
                try db.save(plan)
            }
        }
    }

    static func remove(_ job: TimedPolicy) throws {
        _ = try unload(job)
        try FileManager.default.removeItem(at: job.file)
        if !job.legacy {
            let db = store(job.id)
            try db.locked { try FileManager.default.removeItem(at: db.file) }
            try? FileManager.default.removeItem(at: db.file.appendingPathExtension("lock"))
        }
    }
}

struct AutomationPane: View {
    @ObservedObject var monitor: Monitor
    @PanelState private var jobs: [TimedPolicy] = []
    @PanelState private var date = Date().addingTimeInterval(3600)
    @PanelState private var frequency = PlanFrequency.daily
    @PanelState private var weekday = Calendar.current.component(.weekday, from: Date())
    @PanelState private var monthDay = Calendar.current.component(.day, from: Date())
    @PanelState private var action = "full"
    @PanelState private var limit = 80
    @PanelState private var message: String?
    private var args: [String] {
        switch action {
        case "full","cancel": return ["charge",action]
        case "calibrate": return ["calibration","start"]
        default: return ["limit",String(limit)]
        }
    }
    private var limits: [Int] { monitor.reading?.control?.capabilities.supportedLimits ?? [] }
    private var history: [(String, PlanEvent)] {
        jobs.flatMap { job in job.plan.events.map { (job.title, $0) } }.sorted { $0.1.time > $1.1.time }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            GroupBox("充电计划") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("执行动作", selection: $action) {
                        Text("一次充满").tag("full"); Text("设置上限").tag("limit"); Text("结束临时充电").tag("cancel")
                        if monitor.reading?.control?.capabilities.calibration == true { Text("开始校准").tag("calibrate") }
                    }
                    if action == "limit" {
                        if limits.isEmpty { Stepper("目标上限  \(limit)%", value: $limit, in: 10...100) }
                        else { Picker("目标上限", selection: $limit) {
                            ForEach(Array(Set(limits + [100])).sorted(), id: \.self) { Text("\($0)%").tag($0) }
                        } }
                    }
                    Picker("重复", selection: $frequency) {
                        ForEach(PlanFrequency.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    HStack {
                        if frequency == .weekly {
                            Picker("日期", selection: $weekday) {
                                ForEach(1...7, id: \.self) { Text(["周日","周一","周二","周三","周四","周五","周六"][$0 - 1]).tag($0) }
                            }
                        }
                        if frequency == .monthly { Stepper("每月 \(monthDay) 日", value: $monthDay, in: 1...31) }
                        DatePicker("执行时间", selection: $date, displayedComponents: frequency == .once ? [.date,.hourAndMinute] : [.hourAndMinute])
                    }
                    Button("添加计划") { perform {
                        let c = Calendar.current.dateComponents([.hour,.minute], from: date)
                        let rule = PlanRule(frequency: frequency, hour: c.hour!, minute: c.minute!, weekday: weekday, day: monthDay)
                        let next = frequency == .once ? Calendar.current.dateInterval(of: .minute, for: date)?.start : rule.next(after: Date())
                        guard let next, next > Date() else { throw PlanError("请选择未来的执行时间。") }
                        try TaskLibrary.create(PlanRecord(rule: rule, arguments: args, next: next))
                    } }.disabled(monitor.reading?.control == nil || (action == "limit" && !limits.isEmpty && !limits.contains(limit) && limit != 100))
                    Text("退出 App 后计划继续生效。错过多个周期时，唤醒或下次登录后合并执行一次。").font(.caption).foregroundStyle(.secondary)
                }.padding(8)
            }
            GroupBox("已安排") {
                VStack(alignment: .leading, spacing: 10) {
                    if jobs.isEmpty { Text("暂无充电计划").foregroundStyle(.secondary) }
                    ForEach(jobs) { job in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(job.title)
                                Text(job.plan.rule.description + " · " + (job.plan.next?.formatted(date: .abbreviated, time: .shortened) ?? "已结束"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if job.plan.next != nil {
                                Button("跳过本次") { perform { try TaskLibrary.adjust(job, postpone: false) } }
                                Button("推迟 1 小时") { perform { try TaskLibrary.adjust(job, postpone: true) } }.disabled(job.plan.postponed)
                            }
                            Button("移除") { perform { try TaskLibrary.remove(job) } }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            GroupBox("计划记录") {
                VStack(alignment: .leading, spacing: 6) {
                    if history.isEmpty { Text("暂无执行记录").foregroundStyle(.secondary) }
                    ForEach(Array(history.prefix(20).enumerated()), id: \.offset) { _, item in
                        Text("\(item.1.time.formatted(date: .abbreviated, time: .shortened))  ·  \(item.0)  ·  \(item.1.result)")
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            GroupBox("快捷指令") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("在「快捷指令」中搜索 WattDeck，可管理充电上限，读取电量、电池温度和供电状态。")
                    Button("复制当前动作命令") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("\"\(ControlStatus.engine)\" " + args.joined(separator:" "), forType: .string)
                        message = "已复制。"
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            if let message { Text(message).font(.caption).textSelection(.enabled) }
        }.onAppear { reload() }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in reload() }
    }
    private func perform(_ action: () throws -> Void) {
        do { try action(); message = nil; reload() } catch { message = error.localizedDescription }
    }
    private func reload() {
        do { jobs = try TaskLibrary.list() } catch { message = error.localizedDescription }
    }
}
