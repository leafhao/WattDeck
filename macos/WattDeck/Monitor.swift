import AppKit
import Foundation
import IOKit.ps

struct BatteryReading: Decodable {
    let Charging: Bool
    let FullyCharged: Bool
    let Voltage: Double
    let Amperage: Double
    let CycleCount: Int
    let DesignCapacity: Int
    let MaxCapacity: Int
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
    let plugged: Bool?
    let previous: PreviousSettings?
    let configError: Bool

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

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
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
                reading = fresh
                lastRead = date
                errorText = nil
                do {
                    let day = Int(date.timeIntervalSince1970 / 86400)
                    if journalDay != day {
                        samples = try journal.load(now: date)
                        journalDay = day
                    }
                    if samples.last.map({ date.timeIntervalSince($0.time) >= 25 }) ?? true {
                        let sample = Sample(time: date, level: fresh.percent, watts: fresh.battery.watts)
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
