import SwiftUI

struct TimedPolicy: Identifiable {
    let file: URL
    let label: String
    let arguments: [String]
    let hour: Int
    let minute: Int
    let weekday: Int?
    var id: String { label }
    var title: String {
        switch arguments.first {
        case "charge": return arguments.last == "full" ? "一次充满" : "结束临时充电"
        case "calibration": return "开始校准"
        default: return "充电上限 \(arguments.last ?? "")%"
        }
    }
    var time: String {
        let day = weekday.map { ["周日","周一","周二","周三","周四","周五","周六"][$0 % 7] } ?? "每天"
        return String(format: "%@  %02d:%02d",day,hour,minute)
    }
}

enum TaskLibrary {
    static let prefix = "io.github.leafhao.WattDeck.task."
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
    static var domain: String { "gui/\(getuid())" }
    static func list() throws -> [TimedPolicy] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "plist" }.compactMap { url in
                let data = try Data(contentsOf: url)
                guard let dict = try PropertyListSerialization.propertyList(from: data,format:nil) as? [String:Any],
                      let args = dict["ProgramArguments"] as? [String], args.first == ControlStatus.engine,
                      let calendar = dict["StartCalendarInterval"] as? [String:Int],
                      let h = calendar["Hour"], let m = calendar["Minute"],
                      (0..<24).contains(h), (0..<60).contains(m), (0...7).contains(calendar["Weekday"] ?? 0),
                      let label = dict["Label"] as? String, label + ".plist" == url.lastPathComponent else { return nil }
                return TimedPolicy(file:url,label:label,arguments:Array(args.dropFirst()),hour:h,minute:m,weekday:calendar["Weekday"])
            }.sorted { $0.time < $1.time }
    }
    static func create(args: [String], hour: Int, minute: Int, weekday: Int?) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories:true)
        let log = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/WattDeck")
        try fm.createDirectory(at: log, withIntermediateDirectories:true)
        let label = prefix + UUID().uuidString
        let url = folder.appendingPathComponent(label + ".plist")
        var calendar = ["Hour":hour,"Minute":minute]
        calendar["Weekday"] = weekday
        let spec: [String:Any] = ["Label":label,"ProgramArguments":[ControlStatus.engine] + args,
             "StartCalendarInterval":calendar, "StandardErrorPath":log.appendingPathComponent(label + ".log").path]
        try PropertyListSerialization.data(fromPropertyList: spec,format:.xml,options:0).write(to:url,options:.atomic)
        do { _ = try SystemCommand.run("/bin/launchctl",["bootstrap",domain,url.path]) }
        catch { try? fm.removeItem(at:url); throw error }
    }
    static func remove(_ job: TimedPolicy) throws {
        if (try? SystemCommand.run("/bin/launchctl",["print",domain + "/" + job.label])) != nil {
            _ = try SystemCommand.run("/bin/launchctl",["bootout",domain + "/" + job.label])
        }
        try FileManager.default.removeItem(at:job.file)
    }
}

struct AutomationPane: View {
    @ObservedObject var monitor: Monitor
    @PanelState private var jobs: [TimedPolicy] = []
    @PanelState private var date = Date()
    @PanelState private var day = -1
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
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            GroupBox("充电计划") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("执行动作", selection:$action) {
                        Text("一次充满").tag("full"); Text("设置上限").tag("limit"); Text("结束临时充电").tag("cancel")
                        if monitor.reading?.control?.capabilities.calibration == true { Text("开始校准").tag("calibrate") }
                    }
                    if action == "limit" { Stepper("目标上限  \(limit)%",value:$limit,in:10...100) }
                    HStack {
                        Picker("重复",selection:$day) {
                            Text("每天").tag(-1)
                            ForEach(0..<7) { Text(["周日","周一","周二","周三","周四","周五","周六"][$0]).tag($0) }
                        }
                        DatePicker("时间",selection:$date,displayedComponents:.hourAndMinute)
                    }
                    Button("添加计划") {
                        let c = Calendar.current.dateComponents([.hour,.minute],from:date)
                        do {
                            try TaskLibrary.create(args:args,hour:c.hour ?? 0,minute:c.minute ?? 0,weekday:day == -1 ? nil : day)
                            reload()
                        } catch { message = error.localizedDescription }
                    }.disabled(monitor.reading?.control == nil)
                    Text("登录期间由 macOS 调度，退出窗口后继续执行。睡眠期间错过的任务在唤醒后调度。")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(8)
            }
            GroupBox("已安排") {
                VStack(alignment:.leading,spacing:8) {
                    if jobs.isEmpty { Text("暂无充电计划").foregroundStyle(.secondary) }
                    ForEach(jobs) { job in
                        HStack {
                            Text(job.time).monospacedDigit(); Text(job.title); Spacer()
                            Button("移除") {
                                do { try TaskLibrary.remove(job); reload() } catch { message = error.localizedDescription }
                            }
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(8)
            }
            GroupBox("快捷指令") {
                VStack(alignment:.leading,spacing:8) {
                    Text("在「快捷指令」中搜索 WattDeck，可设置充电上限、一次充满或恢复限额。其他动作可以复制为 Shell 命令。")
                    Button("复制当前动作命令") {
                        let text = "\"\(ControlStatus.engine)\" " + args.joined(separator:" ")
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text,forType:.string)
                        message = "已复制。启用 WattDeck 后台后即可执行。"
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(8)
            }
            if let message { Text(message).font(.caption).textSelection(.enabled) }
        }.onAppear { reload() }
    }
    private func reload() {
        do { jobs = try TaskLibrary.list(); message = nil } catch { message = error.localizedDescription }
    }
}
