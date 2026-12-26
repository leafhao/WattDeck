import AppKit
import Foundation
import IOKit.ps
import IOKit

struct BatteryReading: Decodable {
    let Charging: Bool
    let FullyCharged: Bool
    let Voltage: Double
    let Amperage: Double
    let CycleCount: Int
    let DesignCapacity: Int
    let MaxCapacity: Int
    let InputVoltage: Double
    let InputAmperage: Double
    var inputWatts: Double? { InputVoltage > 0 ? InputVoltage * InputAmperage : nil }
    var watts: Double? { Voltage > 0 ? Voltage * Amperage : nil }
}

struct PreviousSettings: Decodable {
    let upper: Int
    let lower: Int
    let adapter: Bool
}

struct Reading: Decodable {
    let battery: BatteryReading
    var percent: Int?
    var plugged: Bool?
    let previous: PreviousSettings?
    let configError: Bool
    let control: ControlStatus?
    var temperature: Double?
    var rawPercent: Int?
    var remainingMinutes: Int?
    var hardwarePercent: Int? { rawPercent }

    var supply: SupplyState {
        if battery.Charging { return .charging }
        if let watts = battery.watts, watts < -0.1 {
            switch plugged { case true: return .wiredDrain; case false: return .battery; default: return .unknown }
        }
        if plugged == true { return .holding }
        if plugged == false { return .battery }
        return .unknown
    }

    var state: String {
        if battery.Charging { return "正在充电" }
        if let watts = battery.watts, watts < -0.1 { return "正在放电" }
        return battery.FullyCharged ? "已充满" : "未充电"
    }

    static func fetch() throws -> Reading {
        let probe = Process()
        probe.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/wattdeck-probe")
        let output = Pipe()
        probe.standardOutput = output
        try probe.run()
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        probe.waitUntilExit()
        guard probe.terminationStatus == 0 else { throw MonitorError.unavailable }
        var reading = try JSONDecoder().decode(Self.self, from: bytes)
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if entry != 0 {
            defer { IOObjectRelease(entry) }
            func number(_ name: String) -> Double? {
                (IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.doubleValue
            }
            if reading.plugged == nil, let connected = number("ExternalConnected") {
                reading.plugged = connected != 0
            }
            let details = IORegistryEntryCreateCFProperty(entry, "BatteryData" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
            let remaining = number("AppleRawCurrentCapacity") ?? (details?["RemainingCapacity"] as? NSNumber)?.doubleValue
            let full = number("AppleRawMaxCapacity") ?? (details?["FullChargeCapacity"] as? NSNumber)?.doubleValue
            if let remaining, let full, full > 0, (0...full).contains(remaining) {
                reading.rawPercent = Int((100 * remaining / full).rounded())
            }
            if reading.temperature == nil, let centi = number("Temperature"), (1...8000).contains(centi) {
                reading.temperature = centi / 100
            }
        }
        // Prefer the same displayed percentage as the macOS battery menu.
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let values = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      let current = values[kIOPSCurrentCapacityKey] as? Int,
                      let maximum = values[kIOPSMaxCapacityKey] as? Int,
                      maximum > 0, (0...maximum).contains(current) else { continue }
                reading.percent = Int((Double(current) * 100 / Double(maximum)).rounded())
                let key = reading.battery.Charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
                if let minutes = values[key] as? Int, minutes > 0 { reading.remainingMinutes = minutes }
                break
            }
        }
        return reading
    }
}

enum MonitorError: LocalizedError {
    case unavailable
    var errorDescription: String? { "未能读取 Mac 电池，请稍后刷新。" }
}

struct Sample: Codable, Identifiable {
    let time: Date
    let level: Int?
    let watts: Double?
    var temperature: Double?
    var capacity: Int?
    var cycles: Int?
    var id: Date { time }
}

struct Journal {
    let folder: URL
    static let retention: TimeInterval = 7 * 86400

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = support.appendingPathComponent("WattDeck/History", isDirectory: true)
    }

    func load(now: Date) throws -> [Sample] {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let cutoff = now.addingTimeInterval(-Self.retention)
        var samples: [Sample] = []
        for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            guard file.pathExtension == "jsonl",
                  let day = Int(file.deletingPathExtension().lastPathComponent) else { continue }
            if Double(day + 1) * 86400 <= cutoff.timeIntervalSince1970 {
                try fm.removeItem(at: file)
                continue
            }
            let data = try Data(contentsOf: file)
            for line in data.split(separator: 10) {
                if let sample = try? JSONDecoder().decode(Sample.self, from: Data(line)),
                   sample.time >= cutoff, sample.time <= now { samples.append(sample) }
            }
        }
        return samples.sorted { $0.time < $1.time }
    }

    func append(_ sample: Sample) throws {
        let day = Int(sample.time.timeIntervalSince1970 / 86400)
        let file = folder.appendingPathComponent("\(day).jsonl")
        var data = try JSONEncoder().encode(sample)
        data.append(10)
        if !FileManager.default.fileExists(atPath: file.path) {
            try data.write(to: file, options: .atomic)
            return
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }
}

@MainActor
final class Monitor: ObservableObject {
    @Published var reading: Reading?
    @Published var samples: [Sample] = []
    @Published var errorText: String?
    @Published var historyError: String?
    @Published var lastRead: Date?
    @Published var busy = false
    private var timer: Timer?
    private var journalDay: Int?
    private let journal = Journal()
    @Published var actionMessage: String?
    @Published var applying = false
    @Published var requestedPage: String?
    @Published var sleepHold: Process?
    func toggleSleepHold() {
        if let p = sleepHold, p.isRunning { p.terminate(); sleepHold = nil; return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        p.arguments = ["-i","-w",String(ProcessInfo.processInfo.processIdentifier),"-t","1800"]
        p.terminationHandler = { [weak self] process in
            Task { @MainActor in if self?.sleepHold === process { self?.sleepHold = nil } }
        }
        do { try p.run(); sleepHold = p } catch { actionMessage = error.localizedDescription }
    }
    private var powerSource: CFRunLoopSource?

    func apply(_ arguments: [String]) {
        guard !applying else { return }
        applying = true
        actionMessage = nil
        Task {
            do {
                _ = try await Task.detached { try SystemCommand.run(ControlStatus.engine, arguments) }.value
                actionMessage = "后台已接受操作。"
            } catch { actionMessage = error.localizedDescription }
            applying = false
            refresh()
        }
    }
    func openInstaller(_ action: String) {
        guard let url = Bundle.main.url(forResource: action, withExtension: "pkg"), NSWorkspace.shared.open(url) else {
            actionMessage = "系统安装器未能打开。"
            return
        }
        actionMessage = action == "install" ? "请在系统安装器中完成授权。启动后将自动读取新后台。" : "请在系统安装器中确认交还控制。"
    }

    init() {
        refresh()
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let owner = Unmanaged<Monitor>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in owner.refresh() }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        resetTimer()
    }

    func resetTimer() {
        timer?.invalidate()
        let stored = UserDefaults.standard.integer(forKey:"samplingSeconds")
        let interval = [3,5,10,20].contains(stored) ? stored : 5
        timer = Timer.scheduledTimer(withTimeInterval: Double(interval), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let fresh = try await Task.detached(priority: .utility) { try Reading.fetch() }.value
                let date = Date()
                BatteryAlerts.observe(fresh)
                reading = fresh
                lastRead = date
                errorText = nil
                do {
                    let day = Int(date.timeIntervalSince1970 / 86400)
                    if journalDay != day {
                        samples = try journal.load(now: date)
                        journalDay = day
                    }
                    if samples.last.map({ date.timeIntervalSince($0.time) >= 29 }) ?? true {
                        let sample = Sample(time: date, level: fresh.percent, watts: fresh.battery.watts, temperature: fresh.temperature, capacity: fresh.battery.MaxCapacity > 0 ? fresh.battery.MaxCapacity : nil, cycles: fresh.battery.CycleCount)
                        try journal.append(sample)
                        samples.append(sample)
                        let cutoff = date.addingTimeInterval(-Journal.retention)
                        samples.removeAll { $0.time < cutoff }
                    }
                    historyError = nil
                } catch { historyError = "历史记录读写失败：\(error.localizedDescription)" }
            } catch {
                reading = nil
                errorText = error.localizedDescription
            }
        }
    }
}
