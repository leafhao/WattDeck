import SwiftUI
import UserNotifications

@MainActor
enum BatteryAlerts {
    static let lowID = "WattDeck.lowBattery"
    static let reviewID = "WattDeck.monthlyReview"
    static let lowKey = "lowBatteryAlerts"
    static let latch = "lowBatteryAlertDelivered"
    static let reviewKey = "monthlyReviewAlerts"
    static let thresholdKey = "lowBatteryAlertThreshold"
    private static var delivering = false
    static func observe(_ reading: Reading) {
        let prefs = UserDefaults.standard
        guard prefs.bool(forKey: lowKey), let level = reading.percent else { return }
        let threshold = prefs.object(forKey: thresholdKey) as? Int ?? 20
        if level >= threshold + 3 {
            if prefs.bool(forKey: latch) { prefs.removeObject(forKey: latch) }
            return
        }
        guard level <= threshold, [.wiredDrain, .battery].contains(reading.supply),
              !prefs.bool(forKey: latch), !delivering else { return }
        delivering = true
        Task {
            defer { delivering = false }
            let request = notification(id: lowID, title: "电池电量较低", body: "当前电量为 \(level)%。", trigger: nil)
            do {
                try await UNUserNotificationCenter.current().add(request)
                prefs.set(true, forKey: latch)
            } catch { NSLog("WattDeck low battery alert: %@", error.localizedDescription) }
        }
    }

    static func notification(id: String, title: String, body: String, trigger: UNNotificationTrigger?) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }
    static func change(key: String, enabled: Bool) async throws {
        let center = UNUserNotificationCenter.current()
        if enabled {
            guard try await center.requestAuthorization(options: [.alert]) else {
                throw PlanError("请在「系统设置 → 通知 → WattDeck」中允许通知。")
            }
            if key == reviewKey {
                let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 10, minute: 0), repeats: true)
                try await center.add(notification(id: reviewID, title: "每月电池检查", body: "查看电量读数；如有明显跳变，可在充电策略中查看校准支持情况。", trigger: trigger))
            }
        } else {
            let id = key == reviewKey ? reviewID : lowID
            center.removePendingNotificationRequests(withIdentifiers: [id])
            center.removeDeliveredNotifications(withIdentifiers: [id])
        }
        if key == lowKey { UserDefaults.standard.removeObject(forKey: latch) }
        UserDefaults.standard.set(enabled, forKey: key)
    }
}

struct BatteryAlertSettings: View {
    @AppStorage("lowBatteryAlerts") private var low = false
    @AppStorage("monthlyReviewAlerts") private var monthly = false
    @AppStorage("lowBatteryAlertThreshold") private var threshold = 20
    @PanelState private var busy = false
    @PanelState private var error: String?
    var body: some View {
        GroupBox("电池提醒") {
            VStack(alignment: .leading, spacing: 10) {
                toggle("低电量提醒", low, BatteryAlerts.lowKey)
                if low {
                    Stepper("电量降至 \(threshold)% 时提醒", value: $threshold, in: 5...50, step: 5)
                        .onChange(of: threshold) { _, _ in UserDefaults.standard.removeObject(forKey: BatteryAlerts.latch) }
                }
                toggle("每月 1 日 10:00 提醒检查电池校准", monthly, BatteryAlerts.reviewKey)
                if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
            }.disabled(busy).frame(maxWidth: .infinity, alignment: .leading).padding(10)
        }
    }
    private func toggle(_ name: String, _ enabled: Bool, _ key: String) -> some View {
        Toggle(name, isOn: Binding(get: { enabled }, set: { value in
            busy = true
            Task { @MainActor in
                defer { busy = false }
                do { try await BatteryAlerts.change(key: key, enabled: value); error = nil }
                catch let failure { error = failure.localizedDescription }
            }
        }))
    }
}
