import SwiftUI

@main
struct WattDeckApp: App {
    @StateObject private var monitor = Monitor()
    var body: some Scene {
        Window("WattDeck", id: "dashboard") {
            Dashboard(monitor: monitor)
        }
        .defaultSize(width: 900, height: 620)

        MenuBarExtra {
            QuickPanel(monitor: monitor)
        } label: {
            Label(monitor.reading?.percent.map { "\($0)%" } ?? "WattDeck",
                  systemImage: "bolt.batteryblock")
        }
        .menuBarExtraStyle(.window)
    }
}

struct QuickPanel: View {
    @ObservedObject var monitor: Monitor
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("WattDeck", systemImage: "bolt.batteryblock").font(.headline)
            Text(monitor.reading?.percent.map { "\($0)%" } ?? "—")
                .font(.system(size: 42, weight: .semibold, design: .rounded))
            HStack {
                Text(monitor.reading?.state ?? monitor.errorText ?? "正在读取")
                Spacer()
                Text(wattText(monitor.reading?.battery.watts)).monospacedDigit()
            }
            Divider()
            HStack {
                Button("打开总览") {
                    openWindow(id: "dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("退出") { NSApp.terminate(nil) }
            }
        }.padding(18).frame(width: 270)
    }
}
