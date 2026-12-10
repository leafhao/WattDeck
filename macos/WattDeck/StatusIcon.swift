import AppKit
import SwiftUI

enum MenuStyle: String, CaseIterable {
    case live = "实时状态电池", level = "仅电量电池", compact = "状态符号"
}

enum StatusIcon {
    // Return a single template image. MenuBarExtra can discard Text siblings on some macOS releases.
    static func draw(level: Int?, state: SupplyState, style: String, suffix: String) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let label = suffix as NSString
        let compact = style == MenuStyle.compact.rawValue
        let symbol = style == MenuStyle.level.rawValue ? "" : state.symbol
        let symbolWidth: CGFloat = symbol.isEmpty ? 0 : 11
        let glyphWidth: CGFloat = compact ? 15 : 26 + symbolWidth
        let width = glyphWidth + (suffix.isEmpty ? 0 : ceil(label.size(withAttributes: attributes).width) + 3)
        let image = NSImage(size: NSSize(width: width, height: 18), flipped: false) { _ in
            NSColor.black.set()
            if !compact {
                let outline = NSBezierPath(roundedRect: NSRect(x: 0.8, y: 3.4, width: 21.8, height: 11.2), xRadius: 3, yRadius: 3)
                outline.lineWidth = 1.25
                outline.stroke()
                NSBezierPath(roundedRect: NSRect(x: 23.4, y: 7, width: 1.7, height: 4), xRadius: 0.8, yRadius: 0.8).fill()
                if let level, level > 0 {
                    let w = 18.3 * CGFloat(min(100, level)) / 100
                    NSBezierPath(roundedRect: NSRect(x: 2.5, y: 5.1, width: w, height: 7.8), xRadius: min(1.5, w / 2), yRadius: 1.5).fill()
                }
            }
            let glyph = compact && symbol.isEmpty ? "battery.50percent" : symbol
            if !glyph.isEmpty, let image = NSImage(systemSymbolName: glyph, accessibilityDescription: nil) {
                let maxWidth: CGFloat = compact ? 14 : 9
                let scale = min(maxWidth / image.size.width, 13 / image.size.height)
                let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: NSRect(x: compact ? 0 : 26, y: (18-size.height)/2, width: size.width, height: size.height))
            }
            label.draw(at: NSPoint(x: glyphWidth + 3, y: (18 - label.size(withAttributes: attributes).height)/2), withAttributes: attributes)
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct MenuIconView: View {
    @ObservedObject var monitor: Monitor
    @AppStorage("menuStyle") var style = MenuStyle.live.rawValue
    @AppStorage("menuPercent") var percent = true
    @AppStorage("menuWatts") var watts = false
    var body: some View {
        let r = monitor.reading
        let suffix = [percent ? (r?.percent.map { "\($0)%" } ?? "—%") : nil,
                      watts ? wattText(r?.battery.watts) : nil].compactMap { $0 }.joined(separator: "  ")
        Image(nsImage: StatusIcon.draw(level: r?.percent, state: r?.supply ?? .unknown, style: style, suffix: suffix))
            .accessibilityLabel("WattDeck，\(r?.supply.rawValue ?? "读取中")，\(suffix)")
    }
}

enum PopupWidget: String, CaseIterable {
    case flow = "电力流向", specs = "电池规格", charge = "充电控制"
    static let initial = "电力流向,电池规格,充电控制"
    static func order(_ stored: String) -> [Self] {
        let items = stored.split(separator:",").compactMap { Self(rawValue:String($0)) }
        return items.count == allCases.count && Set(items).count == items.count ? items : allCases
    }
}

struct AppearancePane: View {
    @ObservedObject var monitor: Monitor
    @AppStorage("menuStyle") var style = MenuStyle.live.rawValue
    @AppStorage("menuPercent") var percent = true
    @AppStorage("menuWatts") var watts = false
    @AppStorage("popupFlow") var flow = true
    @AppStorage("popupSpecs") var specs = true
    @AppStorage("popupControls") var controls = true
    @AppStorage("popupOrder") var order = PopupWidget.initial
    @AppStorage("samplingSeconds") var interval = 5
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("菜单栏") {
                VStack(alignment: .leading, spacing: 12) {
                    LabeledContent("当前效果") { MenuIconView(monitor: monitor) }
                    Picker("图标样式", selection: $style) {
                        ForEach(MenuStyle.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                    }.pickerStyle(.segmented)
                    Toggle("显示电量百分比", isOn: $percent)
                    Toggle("显示电池净功率", isOn: $watts)
                    Picker("状态刷新",selection:$interval) {
                        ForEach([3,5,10,20],id:\.self) { Text("\($0) 秒").tag($0) }
                    }.onChange(of:interval) { _, _ in monitor.resetTimer() }
                    Divider()
                    HStack {
                        ForEach([SupplyState.charging, .holding, .wiredDrain, .battery], id: \.self) { state in
                            VStack(spacing: 6) {
                                Image(nsImage: StatusIcon.draw(level: 65, state: state, style: style, suffix: ""))
                                Text(state.rawValue).font(.caption)
                            }.frame(maxWidth: .infinity)
                        }
                    }
                }.padding(10)
            }
            GroupBox("菜单栏弹窗组件") {
                VStack(alignment: .leading, spacing: 10) {
                    let items = PopupWidget.order(order)
                    ForEach(Array(items.enumerated()), id:\.element) { i, item in
                        HStack {
                            Toggle(item.rawValue, isOn: item == .flow ? $flow : item == .specs ? $specs : $controls)
                            Spacer()
                            Button { move(i, -1) } label: { Image(systemName:"chevron.up") }.disabled(i == 0).accessibilityLabel("上移" + item.rawValue)
                            Button { move(i, 1) } label: { Image(systemName:"chevron.down") }.disabled(i + 1 == items.count).accessibilityLabel("下移" + item.rawValue)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
        }
    }
    private func move(_ i: Int, _ delta: Int) {
        var items = PopupWidget.order(order)
        items.swapAt(i,i + delta)
        order = items.map(\.rawValue).joined(separator:",")
    }
}
