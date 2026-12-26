import AppKit
import ServiceManagement
import SwiftUI

enum MenuStyle: String, CaseIterable {
    case live = "实时状态电池", level = "仅电量电池", compact = "状态符号"
}

private extension SupplyState {
    func menuTint(dark: Bool) -> NSColor {
        let ink = dark ? NSColor(white: 0.98, alpha: 1) : NSColor(white: 0.20, alpha: 1)
        let accent: NSColor
        switch self {
        case .charging: accent = .systemGreen
        case .holding: accent = .systemBlue
        case .wiredDrain: accent = .systemOrange
        case .battery, .unknown: return ink
        }
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        var tint = ink
        appearance.performAsCurrentDrawingAppearance {
            if let rgb = accent.usingColorSpace(.sRGB) {
                tint = ink.blended(withFraction: 0.34, of: rgb) ?? ink
            }
        }
        return tint
    }
}

enum StatusIcon {
    static func draw(level: Int?, state: SupplyState, style: String, showPercent: Bool,
                     colored: Bool, power: String = "", dark: Bool = false) -> NSImage {
        let symbolOnly = style == MenuStyle.compact.rawValue
        let hasDigits = showPercent && !symbolOnly
        let width: CGFloat = symbolOnly ? 16 : (hasDigits ? 26 : 25)
        let foreground: NSColor = colored && dark ? .white : .black
        let powerAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: foreground
        ]
        let trailing = power as NSString
        let extra = power.isEmpty ? 0 : ceil(trailing.size(withAttributes: powerAttributes).width) + 3
        let image = NSImage(size: NSSize(width: width + extra, height: 18), flipped: false) { _ in
            let tint = colored ? state.menuTint(dark: dark).withAlphaComponent(0.90) : NSColor.black
            if symbolOnly {
                let symbol = state.symbol.isEmpty ? "battery.50percent" : state.symbol
                drawSymbol(symbol, in: NSRect(x: 1, y: 2, width: 14, height: 14), color: colored ? tint : .black)
            } else {
                let body = NSRect(x: 0.5, y: 3.5, width: width - 3.5, height: 11)
                let outline = NSBezierPath(roundedRect: body, xRadius: 3.3, yRadius: 3.3)
                let inner = body.insetBy(dx: 0.7, dy: 0.7)
                let fill = NSRect(x: inner.minX, y: inner.minY,
                                  width: inner.width * CGFloat(min(100, max(0, level ?? 0))) / 100,
                                  height: inner.height)
                let rim = foreground.withAlphaComponent(colored ? 0.55 : 0.75)
                rim.setStroke()
                outline.lineWidth = 0.75
                outline.stroke()
                rim.setFill()
                NSBezierPath(roundedRect: NSRect(x: width - 2, y: 7, width: 1.5, height: 4),
                             xRadius: 0.9, yRadius: 0.9).fill()

                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect: inner, xRadius: 2, yRadius: 2).addClip()
                tint.setFill()
                fill.fill()
                NSGraphicsContext.restoreGraphicsState()

                let text = hasDigits ? (level.map { String(min(100, max(0, $0))) } ?? "–") : ""
                let symbol = style == MenuStyle.level.rawValue ? "" : state.symbol
                // Let the wallpaper show through lettering over the fill. Over the empty
                // part, use menu-bar ink so a low charge still has a readable number.
                let lettering = NSImage(size: NSSize(width: width, height: 18), flipped: false) { _ in
                    drawContents(text, symbol, in: body, color: foreground)
                    return true
                }
                let bounds = NSRect(origin: .zero, size: lettering.size)
                let empty = NSRect(x: fill.maxX, y: 0, width: width - fill.maxX, height: 18)
                NSGraphicsContext.saveGraphicsState()
                empty.clip()
                lettering.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
                NSGraphicsContext.restoreGraphicsState()
                if fill.width > 0 {
                    NSGraphicsContext.saveGraphicsState()
                    fill.clip()
                    lettering.draw(in: bounds, from: .zero, operation: .destinationOut, fraction: 1)
                    NSGraphicsContext.restoreGraphicsState()
                }
            }
            if !power.isEmpty {
                trailing.draw(at: NSPoint(x: width + 3, y: (18 - trailing.size(withAttributes: powerAttributes).height) / 2),
                              withAttributes: powerAttributes)
            }
            return true
        }
        image.isTemplate = !colored
        return image
    }

    private static func drawContents(_ digits: String, _ symbol: String, in body: NSRect, color: NSColor) {
        let text = digits as NSString
        let fontSize: CGFloat = digits.count == 3 && !symbol.isEmpty ? 8 : 9.5
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold), .foregroundColor: color
        ]
        let size = text.size(withAttributes: attributes)
        let gap: CGFloat = digits.isEmpty || symbol.isEmpty ? 0 : 0.6
        let symbolWidth: CGFloat = symbol.isEmpty ? 0 : 5.4
        let x = body.midX - (size.width + gap + symbolWidth) / 2
        text.draw(at: NSPoint(x: x, y: body.midY - size.height / 2), withAttributes: attributes)
        if !symbol.isEmpty {
            drawSymbol(symbol, in: NSRect(x: x + size.width + gap, y: body.midY - 3.75,
                                          width: symbolWidth, height: 7.5), color: color)
        }
    }

    private static func drawSymbol(_ name: String, in rect: NSRect, color: NSColor) {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [color])) else { return }
        let scale = min(rect.width / symbol.size.width, rect.height / symbol.size.height)
        let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
        symbol.draw(in: NSRect(x: rect.midX - size.width/2, y: rect.midY - size.height/2,
                               width: size.width, height: size.height))
    }
}

struct MenuIconView: View {
    @ObservedObject var monitor: Monitor
    @AppStorage("menuStyle") var style = MenuStyle.live.rawValue
    @AppStorage("menuPercent") var percent = true
    @AppStorage("menuWatts") var watts = false
    @AppStorage("menuStateColors") var colored = true
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let r = monitor.reading
        let state = r?.supply ?? .unknown
        let power = watts ? wattText(r?.battery.watts) : ""
        let label = r?.percent.map { "\($0)%" } ?? "电量未知"
        Image(nsImage: StatusIcon.draw(level: r?.percent, state: state, style: style, showPercent: percent,
                                       colored: colored, power: power, dark: scheme == .dark))
            .renderingMode(colored ? .original : .template)
            .accessibilityLabel("WattDeck，\(state.rawValue)，\(label)，\(power)")
    }
}

enum PopupWidget: String, CaseIterable {
    case flow = "电力流向", specs = "电池规格", charge = "充电控制"
    static let initial = "电力流向,电池规格,充电控制"
    static func order(_ stored: String) -> [Self] {
        let items = stored.split(separator:",").compactMap { Self(rawValue:String($0)) }
        let ordered = items.count == allCases.count && Set(items).count == items.count ? items : allCases
        #if arch(x86_64)
        return ordered.filter { $0 != .charge }
        #else
        return ordered
        #endif
    }
}

private struct LoginItemToggle: View {
    @SwiftUI.State private var status = SMAppService.mainApp.status
    @SwiftUI.State private var updating = false
    @SwiftUI.State private var failure: String?

    var body: some View {
        Toggle("登录时启动 WattDeck", isOn: Binding(
            get: { status == .enabled || status == .requiresApproval },
            set: update
        )).disabled(updating)
        .onAppear { status = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
        if status == .requiresApproval {
            HStack {
                Text("等待 macOS 批准登录项。")
                Button("打开系统登录项") { SMAppService.openSystemSettingsLoginItems() }
            }
        }
        if let failure { Text(failure).font(.caption).foregroundStyle(.secondary) }
    }

    @MainActor private func update(_ enabled: Bool) {
        updating = true
        failure = nil
        Task { @MainActor in
            defer {
                status = SMAppService.mainApp.status
                updating = false
            }
            do {
                if enabled { try SMAppService.mainApp.register() }
                else { try await SMAppService.mainApp.unregister() }
            } catch { failure = "登录项设置失败：\(error.localizedDescription)" }
        }
    }
}

struct AppearancePane: View {
    @AppStorage("showDockIcon") private var showDockIcon = false
    @ObservedObject var monitor: Monitor
    @AppStorage("menuStyle") var style = MenuStyle.live.rawValue
    @AppStorage("menuPercent") var percent = true
    @AppStorage("menuWatts") var watts = false
    @AppStorage("menuStateColors") var colored = true
    @Environment(\.colorScheme) private var scheme
    @AppStorage("popupFlow") var flow = true
    @AppStorage("popupSpecs") var specs = true
    @AppStorage("popupControls") var controls = true
    @AppStorage("popupOrder") var order = PopupWidget.initial
    @AppStorage("samplingSeconds") var interval = 5
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("应用") {
                VStack(alignment: .leading, spacing: 10) {
                    LoginItemToggle()
                    Toggle("在 Dock 中显示 WattDeck", isOn: $showDockIcon)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            BatteryAlertSettings()
            GroupBox("菜单栏") {
                VStack(alignment: .leading, spacing: 12) {
                    LabeledContent("当前效果") { MenuIconView(monitor: monitor) }
                    Picker("图标样式", selection: $style) {
                        ForEach(MenuStyle.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                    }.pickerStyle(.segmented)
                    Toggle("在电池内显示电量数字", isOn: $percent).disabled(style == MenuStyle.compact.rawValue)
                    Toggle("用颜色区分供电状态", isOn: $colored)
                    Toggle("显示电池净功率", isOn: $watts)
                    Picker("状态刷新",selection:$interval) {
                        ForEach([3,5,10,20],id:\.self) { Text("\($0) 秒").tag($0) }
                    }.onChange(of:interval) { _, _ in monitor.resetTimer() }
                    Divider()
                    HStack {
                        ForEach([SupplyState.charging, .holding, .wiredDrain, .battery], id: \.self) { state in
                            VStack(spacing: 6) {
                                Image(nsImage: StatusIcon.draw(level: 65, state: state, style: style, showPercent: percent,
                                                               colored: colored, dark: scheme == .dark))
                                    .renderingMode(colored ? .original : .template)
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
        #if arch(x86_64)
        items.append(.charge)
        #endif
        order = items.map(\.rawValue).joined(separator:",")
    }
}
