import SwiftUI
import UserNotifications

private extension UserDefaults {
    @objc dynamic var showDockIcon: Bool { bool(forKey: "showDockIcon") }
}

final class WattDeckAppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var dockPreference: NSKeyValueObservation?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .list])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        dockPreference = UserDefaults.standard.observe(\.showDockIcon, options: [.initial, .new]) { _, _ in
            Task { @MainActor in
                let policy: NSApplication.ActivationPolicy = UserDefaults.standard.showDockIcon ? .regular : .accessory
                if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
            }
        }
    }
}

@main
struct WattDeckApp: App {
    @NSApplicationDelegateAdaptor(WattDeckAppDelegate.self) private var appDelegate
    @StateObject private var monitor = Monitor()
    var body: some Scene {
        Window("WattDeck", id: "dashboard") {
            Dashboard(monitor: monitor)
        }
        .defaultSize(width: 900, height: 620)

        MenuBarExtra {
            QuickPanel(monitor: monitor)
        } label: {
            MenuIconView(monitor: monitor)
        }
        .menuBarExtraStyle(.window)
    }
}

struct QuickPanel: View {
    @ObservedObject var monitor: Monitor
    @Environment(\.openWindow) private var openWindow
    @AppStorage("popupOrder") var order = PopupWidget.initial
    @AppStorage("popupFlow") var flow = true
    @AppStorage("popupSpecs") var specs = true
    @AppStorage("popupControls") var controls = true
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("WattDeck", systemImage: "bolt.batteryblock").font(.headline)
                Spacer()
                Button { show("外观") } label: { Image(systemName: "gearshape") }.help("外观设置")
            }
            HStack(alignment: .firstTextBaseline) {
                Text(monitor.reading?.percent.map { "\($0)%" } ?? "—")
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                Spacer()
                Text(monitor.reading?.supply.rawValue ?? "正在读取").foregroundStyle(.secondary)
            }
            ForEach(PopupWidget.order(order),id:\.self) { item in
                switch item {
                case .flow: if flow { FlowView(reading: monitor.reading) }
                case .specs: if specs {
                    LabeledContent("电池温度", value: temperatureText(monitor.reading?.temperature))
                    LabeledContent("电池净功率", value: wattText(monitor.reading?.battery.watts))
                }
                case .charge: if controls { ChargeControls(monitor: monitor, compact: true) }
                }
            }
            if let error = monitor.actionMessage { Text(error).font(.caption).lineLimit(3) }
            Divider()
            HStack {
                Button("打开仪表板") { show("电池总览") }
                Spacer()
                Button("退出") { NSApp.terminate(nil) }
            }
        }.padding(16).frame(width: 350)
    }
    func show(_ page: String) {
        monitor.requestedPage = page
        openWindow(id: "dashboard")
        NSApp.activate(ignoringOtherApps: true)
    }
}
