import SwiftUI
import Charts

// Explicitly use the property wrapper when building with standalone Command Line Tools.
private typealias ViewState<Value> = SwiftUI.State<Value>

private let sea = Color(red: 0.15, green: 0.68, blue: 0.54)
private let glacier = Color(red: 0.55, green: 0.96, blue: 0.76)

func wattText(_ value: Double?) -> String {
    value.map { String(format: "%+.1f W", $0) } ?? "—"
}

private enum Page: String, CaseIterable {
    case overview = "电池总览", history = "历史记录", policy = "充电策略"
    var icon: String {
        switch self {
        case .overview: return "bolt.batteryblock"
        case .history: return "chart.xyaxis.line"
        case .policy: return "slider.horizontal.3"
        }
    }
}

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    @ViewState private var page: Page = .overview
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Label("WattDeck", systemImage: "bolt.fill")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .padding(.bottom, 24)
                ForEach(Page.allCases, id: \.self) { item in
                    Button {
                        page = item
                    } label: {
                        Label(item.rawValue, systemImage: item.icon)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 11).padding(.vertical, 9)
                            .background(page == item ? sea.opacity(0.17) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
                Spacer()
                Label("只读监测", systemImage: "waveform.path.ecg").foregroundStyle(.secondary)
            }.padding(18).frame(width: 165).background(.bar)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text(page.rawValue).font(.system(size: 26, weight: .semibold))
                        Spacer()
                        if let time = monitor.lastRead {
                            Text(time, style: .time).font(.callout).foregroundStyle(.secondary)
                        }
                        Button { monitor.refresh() } label: { Image(systemName: "arrow.clockwise") }
                            .disabled(monitor.busy).help("立即刷新").accessibilityLabel("立即刷新")
                    }
                    if let error = monitor.errorText { Text(error).foregroundStyle(.orange) }
                    switch page {
                    case .overview:
                        Hero(reading: monitor.reading)
                        HStack(spacing: 12) {
                            Metric(name: "电源线", icon: "cable.connector", value: cable)
                            Metric(name: "电池电压", icon: "bolt", value: voltage)
                            Metric(name: "充放电循环", icon: "arrow.triangle.2.circlepath", value: cycles)
                        }
                        Trend(monitor: monitor, detailed: false)
                    case .history:
                        Trend(monitor: monitor, detailed: true)
                    case .policy:
                        Policy(monitor: monitor)
                    }
                    if let error = monitor.historyError { Text(error).foregroundStyle(.orange) }
                }.padding(24).frame(maxWidth: 1050)
            }.frame(maxWidth: .infinity)
        }.frame(minWidth: 760, minHeight: 545)
    }

    private var cable: String { monitor.reading?.plugged.map { $0 ? "已连接" : "未连接" } ?? "未知" }
    private var voltage: String {
        guard let v = monitor.reading?.battery.Voltage, v > 0 else { return "—" }
        return String(format: "%.2f V", v)
    }
    private var cycles: String { monitor.reading.map { "\($0.battery.CycleCount) 次" } ?? "—" }
}

private struct Hero: View {
    let reading: Reading?
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                Label(reading?.state ?? "等待读数", systemImage: "waveform.path.ecg")
                    .font(.callout.weight(.medium)).foregroundStyle(glacier)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(reading?.percent.map(String.init) ?? "—")
                        .font(.system(size: 56, weight: .medium, design: .rounded)).monospacedDigit()
                    Text("%").font(.title2)
                }
                Text("电池净功率   \(wattText(reading?.battery.watts))").font(.callout.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
            }
            Spacer()
            HStack(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(0..<12) { i in
                        GeometryReader { g in
                            let fill = min(1, max(0, Double(reading?.percent ?? 0) * 0.12 - Double(i)))
                            ZStack(alignment: .leading) {
                                Rectangle().fill(.white.opacity(0.11))
                                Rectangle().fill(glacier).frame(width: g.size.width * fill)
                            }.clipShape(RoundedRectangle(cornerRadius: 2))
                        }
                    }
                }.padding(7).frame(width: 158, height: 57)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.45), lineWidth: 2))
                Capsule().fill(.white.opacity(0.45)).frame(width: 4, height: 20)
            }.accessibilityHidden(true)
        }.padding(22).foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.08, green: 0.19, blue: 0.2),
                                            Color(red: 0.12, green: 0.31, blue: 0.29)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct Metric: View {
    let name: String
    let icon: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(name, systemImage: icon).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).panel()
    }
}

private extension View {
    func panel() -> some View {
        background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.16)))
    }
}

private struct Policy: View {
    @ObservedObject var monitor: Monitor
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("原版 batt 配置预览", systemImage: "doc.text.magnifyingglass").font(.headline)
            if let r = monitor.reading {
                if let cfg = r.previous {
                    LabeledContent("充电上限", value: cfg.upper == 100 ? "已停用" : "\(cfg.upper)%")
                    LabeledContent("适配器模式", value: cfg.adapter ? "已启用" : "未启用")
                    if cfg.adapter && cfg.upper < 100 {
                        LabeledContent("恢复供电阈值", value: "\(cfg.lower)%")
                    }
                    Divider()
                    Text("从 /etc/batt.json 读取保存的设置。WattDeck 当前只采样，充电仍由现有策略管理。")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(r.configError ? "现有配置无法读取。" : "未发现标准路径下的原版配置。")
                }
            } else { Text("等待采样").foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).panel()
    }
}

private struct Trend: View {
    @ObservedObject var monitor: Monitor
    let detailed: Bool
    @ViewState private var hours = 6
    @ViewState private var power = false

    struct Point: Identifiable {
        let time: Date
        let value: Double
        let group: Int
        var id: Date { time }
    }

    // Keep gaps between sessions. Preserve each bucket's extrema for short power spikes.
    private func points(since start: Date) -> [Point] {
        var points: [Point] = []
        var group = 0
        var previous: Date?
        var bucket = -1
        var pending: [Point] = []
        func flush() {
            guard let first = pending.first, let last = pending.last,
                  let low = pending.min(by: { $0.value < $1.value }),
                  let high = pending.max(by: { $0.value < $1.value }) else { return }
            for p in [first, low, high, last].sorted(by: { $0.time < $1.time }) where points.last?.time != p.time {
                points.append(p)
            }
            pending.removeAll(keepingCapacity: true)
        }
        for s in monitor.samples where s.time >= start {
            guard let v = power ? s.watts : s.level.map(Double.init) else { flush(); previous = nil; continue }
            let b = Int(s.time.timeIntervalSince(start) / max(30, Double(hours) * 3600 / 360))
            if previous.map({ s.time.timeIntervalSince($0) > 75 }) ?? true { flush(); group += 1 }
            if bucket != b { flush(); bucket = b }
            pending.append(Point(time: s.time, value: v, group: group))
            previous = s.time
        }
        flush()
        return points
    }

    var body: some View {
        let end = monitor.lastRead ?? Date()
        let start = end.addingTimeInterval(-Double(hours) * 3600)
        let data = points(since: start)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(detailed ? "采样曲线" : "近期趋势").font(.headline)
                Spacer()
                Picker("指标", selection: $power) {
                    Text("电量").tag(false)
                    Text("净功率").tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Picker("范围", selection: $hours) {
                    Text("1 小时").tag(1)
                    Text("6 小时").tag(6)
                    Text("24 小时").tag(24)
                    Text("7 天").tag(168)
                }.labelsHidden().fixedSize()
            }
            if data.isEmpty {
                Text("等待第一条采样").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90)
            } else {
                let unit = power ? "W" : "%"
                let lower = power ? min(-1, floor(data.map(\.value).min() ?? 0)) : 0
                let upper = power ? max(1, ceil(data.map(\.value).max() ?? 0)) : 100
                Chart(data) { p in
                    LineMark(x: .value("时间", p.time), y: .value(unit, p.value),
                             series: .value("采样段", p.group))
                        .foregroundStyle(sea)
                    PointMark(x: .value("时间", p.time), y: .value(unit, p.value))
                        .symbolSize(data.count < 10 ? 28 : 3).foregroundStyle(sea)
                }
                .chartXScale(domain: start...end)
                .chartYScale(domain: lower...upper)
                .chartYAxisLabel(unit)
                .frame(height: detailed ? 270 : 115)
            }
            Text("App 运行时每 30 秒采样 · 本机保留 7 天").font(.caption).foregroundStyle(.secondary)
        }.padding(16).panel()
    }
}
