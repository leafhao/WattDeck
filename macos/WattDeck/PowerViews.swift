import SwiftUI

typealias PanelState<Value> = SwiftUI.State<Value>
func temperatureText(_ value: Double?) -> String { value.map { String(format: "%.1f °C", $0) } ?? "—" }
private func powerText(_ value: Double?) -> String { value.map { String(format: "%.1f W", $0) } ?? "—" }

struct FlowView: View {
    let reading: Reading?
    var body: some View {
        let battery = reading?.battery
        let input = battery?.inputWatts ?? (reading?.plugged == false ? 0 : nil)
        let load = input.flatMap { adapter in battery?.watts.map { max(0, adapter - $0) } }
        HStack(spacing: 3) {
            node("电源输入", "powerplug.fill", input, .blue)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            node("系统负载", "laptopcomputer", load, .primary)
            Image(systemName: (battery?.watts ?? 0) < -0.1 ? "chevron.left" : "chevron.right").foregroundStyle(.tertiary)
            node("电池", "battery.75percent", battery?.watts, .teal)
        }.frame(maxWidth: .infinity).padding(.vertical, 9)
    }
    private func node(_ name: String, _ symbol: String, _ value: Double?, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color)
            Text(powerText(value)).monospacedDigit().font(.headline)
            Text(name).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

struct ChargeControls: View {
    @ObservedObject var monitor: Monitor
    let compact: Bool
    @PanelState private var upper = 80.0
    @PanelState private var delta = 5
    @PanelState private var releaseHours = 2
    @PanelState private var maxTemp = 35
    private var c: ControlStatus? { monitor.reading?.control }
    private var value: Int? { c?.configuration.limit ?? monitor.reading?.previous?.upper }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("充电上限", systemImage: "slider.horizontal.3").font(.headline)
                Spacer()
                Text("\(Int(upper))%").font(.title3.monospacedDigit())
            }
            let supported = c?.capabilities.supportedLimits ?? []
            let limits = Array(Set(supported + [100])).sorted()
            if supported.isEmpty || limits == Array(10...100) {
                Slider(value: $upper, in: 10...100, step: 1).accessibilityLabel("充电上限")
            } else {
                Picker("充电上限", selection: $upper) {
                    ForEach(limits, id: \.self) { Text("\($0)%").tag(Double($0)) }
                }.pickerStyle(.menu).labelsHidden()
            }
            if let c {
                HStack {
                    Button("应用上限") { monitor.apply(["limit", String(Int(upper))]) }
                        .disabled(Int(upper) == value || !c.capabilities.chargingControl)
                    if c.configuration.chargeOnceTarget != nil {
                        Button("取消临时充电") { monitor.apply(["charge","cancel"]) }
                    } else {
                        Button("一次充满") { monitor.apply(["charge","full"]) }.disabled(!c.capabilities.chargingControl)
                    }
                }
                if !compact {
                    Divider()
                    LabeledContent("控制模式", value: mode(c.capabilities.chargeControlMode))
                    if c.capabilities.chargingControl {
                        if let limit = c.configuration.preDisableLimit, let time = c.configuration.restoreTime {
                            LabeledContent("限额恢复", value: "\(time) · \(limit)%")
                            Button("立即恢复到 \(limit)%") { monitor.apply(["limit", String(limit)]) }
                        } else {
                            HStack {
                                Picker("临时解除限额", selection: $releaseHours) {
                                    ForEach([1, 2, 4, 8, 24], id: \.self) { Text("\($0) 小时").tag($0) }
                                }.fixedSize()
                                Button("开始计时") { monitor.apply(["disable", "--for=\(releaseHours)h"]) }
                                    .disabled(c.configuration.limit >= 100)
                            }
                        }
                    }
                    if c.capabilities.chargingControl && c.capabilities.chargeControlMode != "native" {
                        Stepper("上下限间距  \(delta)%", value: $delta, in: 0...max(0,c.configuration.limit - 1))
                        Button("应用间距") { monitor.apply(["lower-limit-delta",String(delta)]) }
                            .disabled(delta == c.configuration.lowerLimitDelta)
                        if c.capabilities.chargeControlMode == "adapter" {
                            Text("适配器模式会切换外部供电，后台执行时至少保留 5 个百分点的间距。").font(.caption)
                        }
                        Button("立即充至上限") { monitor.apply(["charge","now"]) }
                    }
                    if let thermal = c.thermal, ["adapter","legacy"].contains(c.capabilities.chargeControlMode), monitor.reading?.temperature != nil {
                        Divider()
                        Toggle("过热暂停充电", isOn: Binding(get:{ thermal.threshold > 0 },set:{ monitor.apply(["thermal", $0 ? String(maxTemp) : "0"]) }))
                        Stepper("温度阈值  \(maxTemp) °C",value:$maxTemp,in:30...45)
                        if thermal.threshold > 0 && thermal.threshold != maxTemp {
                            Button("应用温度阈值") { monitor.apply(["thermal",String(maxTemp)]) }
                        }
                        if thermal.holding { Text("已因电池温度暂停充电").foregroundStyle(.orange) }
                        Text(c.capabilities.chargeControlMode == "adapter" ? "高温时切换到电池供电，降温 2°C 后恢复常规策略。电量降至 30% 时退出温控放电。" : "高温时暂停充电，降温 2°C 后恢复常规策略。").font(.caption)
                    }
                    if c.capabilities.sleepHooks {
                        flag("充电至上限前防止空闲睡眠", c.configuration.preventIdleSleep, "prevent-idle-sleep")
                        flag("睡眠前停止充电", c.configuration.disableChargingPreSleep, "disable-charging-pre-sleep")
                    }
                    if (c.capabilities.adapterControl || c.capabilities.chargeControlMode == "adapter"),
                       let enabled = c.configuration.preventSleepOnAdapterDisable {
                        flag("切断外部供电时保持合盖唤醒", enabled, "prevent-sleep-on-adapter-disable")
                        Text("适合合盖连接显示器。启用后，外部供电切断期间 Mac 会继续用电池运行。").font(.caption).foregroundStyle(.secondary)
                    }
                    if c.capabilities.magSafeLED {
                        Picker("MagSafe 指示灯", selection: Binding(get: { c.configuration.controlMagSafeLED }, set: {
                            monitor.apply(["magsafe-led", ["enabled":"enable","disabled":"disable","always-off":"always-off"][$0] ?? "disable"])
                        })) {
                            Text("跟随系统").tag("disabled"); Text("指示充电状态").tag("enabled"); Text("熄灭").tag("always-off")
                        }
                    }
                    if c.capabilities.adapterControl {
                        HStack {
                            Button("放电 15 分钟") { monitor.apply(["adapter","disable","--for=15m"]) }
                            Button("恢复外部供电") { monitor.apply(["adapter","enable"]) }
                        }
                    }
                    Divider()
                    Label("电池校准", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                    if c.capabilities.calibration {
                        HStack {
                            if let cal = c.calibration, cal.phase.lowercased() != "idle" {
                                Text("校准 · \(cal.phase)")
                                if cal.paused { Button("继续") { monitor.apply(["calibration","resume"]) } }
                                else if cal.canPause { Button("暂停") { monitor.apply(["calibration","pause"]) } }
                                if cal.canCancel { Button("结束校准") { monitor.apply(["calibration","cancel"]) } }
                            } else { Button("开始校准") { monitor.apply(["calibration","start"]) } }
                        }
                    } else {
                        Text(c.capabilities.chargeControlMode == "adapter"
                             ? "适配器模式已用外部供电开关维持充电上限，后台无法同时用它执行自动校准。"
                             : "后台未检测到当前模式执行自动校准所需的控制能力。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Divider()
                    HStack {
                        Button("更新充电后台…") { monitor.openInstaller("install") }
                        Button("交还充电控制…") { monitor.openInstaller("restore") }
                    }
                }
            } else {
                if !compact {
                    Text("后台接管后可应用上限、临时充满，并按机型管理 MagSafe 和睡眠。安装器会迁移标准 batt 配置，停用旧服务。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button("启用 WattDeck 充电控制…") { monitor.openInstaller("install") }
            }
        }
        .disabled(monitor.applying)
        .onAppear { upper = Double(value ?? 80); delta = c?.configuration.lowerLimitDelta ?? 5 }
        .onChange(of: c?.thermal?.threshold, initial:true) { _, v in if let v, v > 0 { maxTemp = v } }
        .onChange(of: value) { _, v in if let v { upper = Double(v) } }
        .onChange(of: c?.configuration.lowerLimitDelta) { _, v in if let v { delta = v } }
    }
    private func flag(_ label: String, _ enabled: Bool, _ cmd: String) -> some View {
        Toggle(label, isOn: Binding(get: { enabled }, set: { monitor.apply([cmd, $0 ? "enable" : "disable"]) }))
    }
    private func mode(_ token: String) -> String {
        ["native":"系统限额","adapter":"适配器调节","legacy":"直接充电控制","firmware":"固件限额"][token] ?? token
    }
}

struct HealthView: View {
    let reading: Reading?
    var body: some View {
        let b = reading?.battery
        Grid(alignment: .leading, horizontalSpacing: 36, verticalSpacing: 10) {
            row("系统电量", reading?.percent.map { "\($0)%" }, "硬件电量", reading?.hardwarePercent.map { "\($0)%" })
            row("电池温度", temperatureText(reading?.temperature), "电池电流", b.map { String(format: "%+.2f A",$0.Amperage) })
            row("满充容量", b.flatMap { $0.MaxCapacity > 0 ? "\($0.MaxCapacity) mAh" : nil },
                "设计容量", b.flatMap { $0.DesignCapacity > 0 ? "\($0.DesignCapacity) mAh" : nil })
            row("容量比", b.flatMap { $0.DesignCapacity > 0 && $0.MaxCapacity > 0 ? String(format: "%.0f%%",100 * Double($0.MaxCapacity)/Double($0.DesignCapacity)) : nil },
                "预计剩余时间", reading?.remainingMinutes.map { "\($0) 分钟" })
        }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
    }
    private func row(_ a: String, _ av: String?, _ b: String, _ bv: String?) -> some View {
        GridRow {
            Text(a).foregroundStyle(.secondary); Text(av ?? "—").monospacedDigit()
            Text(b).foregroundStyle(.secondary); Text(bv ?? "—").monospacedDigit()
        }
    }
}

struct EnergyPane: View {
    @ObservedObject var monitor: Monitor
    struct EnergyApp: Identifiable { let id: Int; let name: String; let impact: Double }
    @PanelState private var processes: [EnergyApp] = []
    @AppStorage("energyMinimumImpact") private var minimumImpact = 0
    private var visibleApps: [EnergyApp] { processes.filter { $0.impact >= Double(minimumImpact) } }
    @PanelState private var measuring = false
    @PanelState private var message: String?
    @PanelState private var working = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("电力流向") { FlowView(reading: monitor.reading) }
            GroupBox("电池规格") { HealthView(reading: monitor.reading) }
            GroupBox("电源与睡眠") {
                VStack(alignment: .leading, spacing: 10) {
                    LabeledContent("低电量模式", value: ProcessInfo.processInfo.isLowPowerModeEnabled ? "已启用" : "未启用")
                    HStack {
                        Button("仅电池供电时省电") { energy(true, false) }
                        Button("仅接电时省电") { energy(false, true) }
                        Button("始终省电") { energy(true, true) }
                        Button("关闭省电") { energy(false, false) }
                    }.disabled(working)
                    Button(monitor.sleepHold?.isRunning == true ? "结束保持唤醒" : "保持唤醒 30 分钟") { monitor.toggleSleepHold() }
                    if let message { Text(message).font(.caption).textSelection(.enabled) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            GroupBox("高能耗 App") {
                VStack(alignment: .leading, spacing: 7) {
                    Picker("最低能源影响", selection: $minimumImpact) {
                        Text("全部").tag(0); Text("≥ 5").tag(5); Text("≥ 20").tag(20)
                    }.pickerStyle(.segmented)
                    if visibleApps.isEmpty { Text(measuring ? "正在采样能源影响…" : "本次采样未发现高能耗 App").foregroundStyle(.secondary) }
                    ForEach(visibleApps) { app in
                        HStack {
                            Text(app.name); Spacer(); Text(String(format:"%.1f",app.impact)).monospacedDigit()
                            Button("退出") {
                                guard let running = NSWorkspace.shared.runningApplications.first(where:{
                                    Int($0.processIdentifier) == app.id && $0.localizedName == app.name
                                }) else { refresh(); return }
                                message = running.terminate() ? "已请求 \(app.name) 退出。" : "App 拒绝了退出请求。"
                            }
                        }
                    }
                    Text("按本次采样的相对能源影响排序，包含可归属的子进程。").font(.caption).foregroundStyle(.secondary)
                    Button("刷新能源影响") { refresh() }.disabled(measuring)
                }.frame(maxWidth: .infinity).padding(8)
            }
        }.onAppear { refresh() }
    }
    private func energy(_ battery: Bool, _ ac: Bool) {
        working = true
        Task {
            defer { working = false }
            let script = "do shell script \"/usr/bin/pmset -b lowpowermode \(battery ? 1 : 0) && /usr/bin/pmset -c lowpowermode \(ac ? 1 : 0)\" with administrator privileges"
            do {
                _ = try await Task.detached { try SystemCommand.run("/usr/bin/osascript",["-e",script]) }.value
                message = "系统已更新电源模式。"
                monitor.refresh()
            } catch { message = error.localizedDescription }
        }
    }
    private func refresh() {
        guard !measuring else { return }
        measuring = true
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let names = apps.reduce(into: [Int:String]()) { $0[Int($1.processIdentifier)] = $1.localizedName }
        Task {
            defer { measuring = false }
            do {
                let result = try await Task.detached {
                    try SystemCommand.run("/usr/bin/top",["-l","2","-s","1","-o","power","-stats","pid,ppid,power"])
                }.value
                var records: [Int:(parent:Int,score:Double)] = [:]
                for line in result.split(separator:"\n") {
                    let fields = line.split(whereSeparator: { $0.isWhitespace })
                    if fields.first == "PID" { records.removeAll(keepingCapacity:true); continue }
                    guard fields.count == 3, let pid = Int(fields[0]), let parent = Int(fields[1]), let score = Double(fields[2]) else { continue }
                    records[pid] = (parent,score)
                }
                var sums: [Int:Double] = [:]
                for (pid,record) in records where record.score > 0 {
                    var owner = pid
                    var seen = Set<Int>()
                    while names[owner] == nil, owner > 1, seen.insert(owner).inserted, let row = records[owner] {
                        owner = row.parent
                    }
                    if names[owner] != nil { sums[owner,default:0] += record.score }
                }
                processes = sums.sorted { $0.value > $1.value }.prefix(5).compactMap { pid, score in
                    names[pid].map { EnergyApp(id:pid,name:$0,impact:score) }
                }
            } catch { message = error.localizedDescription }
        }
    }
}
