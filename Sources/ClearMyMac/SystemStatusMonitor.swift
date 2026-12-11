import AppKit
import Darwin
import IOKit.ps
import SwiftUI
import ToolkitShims

@MainActor
final class SystemStatusMonitor: ObservableObject {
    struct Battery: Equatable {
        var percent: Int
        var isCharging: Bool
        var onACPower: Bool
        var minutesRemaining: Int?
    }

    struct Reading: Equatable {
        var cpuPercent: Double = 0
        var memoryUsed: Int64 = 0
        var memoryTotal: Int64 = 0
        var diskFree: Int64 = 0
        var diskTotal: Int64 = 0
        var battery: Battery?
        var netUp: Double = 0
        var netDown: Double = 0
        var uptime: TimeInterval = 0

        var memoryPercent: Double {
            memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) * 100 : 0
        }

        var diskPercent: Double {
            diskTotal > 0 ? Double(diskTotal - diskFree) / Double(diskTotal) * 100 : 0
        }
    }

    enum Health: String {
        case excellent = "Excellent", good = "Good", fair = "Fair", poor = "Needs care"

        var color: Color {
            switch self {
            case .excellent: return Color(red: 0.35, green: 0.95, blue: 0.70)
            case .good: return Theme.glowCyan
            case .fair: return Color(red: 1.0, green: 0.80, blue: 0.35)
            case .poor: return Theme.glowPink
            }
        }
    }

    @Published private(set) var reading = Reading()
    @Published private(set) var cpuHistory: [Double] = []

    enum MemoryAction: Equatable {
        case idle
        case freeing(Double)
        case freed(Int64)
    }

    @Published private(set) var memoryAction = MemoryAction.idle

    func freeUpMemory() {
        if case .freeing = memoryAction { return }
        guard !DemoMode.isEnabled else { return }
        memoryAction = .freeing(0)
        let onProgress: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in
                if case .freeing = self?.memoryAction { self?.memoryAction = .freeing(fraction) }
            }
        }
        Task { [weak self] in
            let freed = await Task.detached(priority: .userInitiated) {
                MemoryFreer.freeUp(progress: onProgress)
            }.value
            guard let self else { return }
            self.memoryAction = .freed(freed)
            SoundFX.play(.success)
            self.refresh()
            try? await Task.sleep(for: .seconds(5))
            if case .freed = self.memoryAction { self.memoryAction = .idle }
        }
    }

    var health: Health {
        let r = reading
        guard r.diskTotal > 0 else { return .good }
        var score = 100.0
        score -= max(0, r.diskPercent - 70) * 1.6
        score -= max(0, r.memoryPercent - 70) * 0.8
        score -= max(0, r.cpuPercent - 60) * 0.5
        switch score {
        case 90...: return .excellent
        case 70..<90: return .good
        case 45..<70: return .fair
        default: return .poor
        }
    }

    private var timer: Timer?
    private var lastNet: (up: UInt64, down: UInt64, at: Date)?
    private var lastCPUTicks: (busy: Double, total: Double)?
    private var activeObserver: NSObjectProtocol?

    func start() {
        guard timer == nil else { return }
        if DemoMode.isEnabled {
            reading = DemoData.reading
            cpuHistory = DemoData.cpuHistory
            return
        }
        // Prime initial CPU tick baseline without blocking any thread
        var b0 = 0.0, t0 = 0.0
        if ToolkitReadCPUTicks(&b0, &t0) == 1 {
            lastCPUTicks = (b0, t0)
        }
        refresh()
        let scheduled = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                // Skip polling when app is in background and no menu bar popover is key
                guard NSApp.isActive || NSApp.windows.contains(where: { $0.isVisible && $0.level == .popUpMenu }) else {
                    return
                }
                self.refresh()
            }
        }
        scheduled.tolerance = 0.6
        RunLoop.main.add(scheduled, forMode: .common)
        timer = scheduled

        if activeObserver == nil {
            activeObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        let previousNet = lastNet
        let previousTicks = lastCPUTicks
        let prevReading = reading

        Task.detached(priority: .utility) { [weak self] in
            var used: Int64 = 0
            var total: Int64 = 0
            ToolkitSystemMemory(&used, &total)

            var busyTicks = 0.0
            var totalTicks = 0.0
            let hasTicks = ToolkitReadCPUTicks(&busyTicks, &totalTicks) == 1
            var cpu = prevReading.cpuPercent
            if hasTicks, let prev = previousTicks {
                let dTotal = totalTicks - prev.total
                let dBusy = busyTicks - prev.busy
                if dTotal > 0 {
                    cpu = min(max(dBusy / dTotal * 100.0, 0), 100)
                }
            }

            let values = try? URL(fileURLWithPath: "/").resourceValues(
                forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
            )
            let net = Self.networkCounters()
            let now = Date()
            var up = 0.0, down = 0.0
            if let previousNet {
                let dt = max(now.timeIntervalSince(previousNet.at), 0.1)
                if net.up >= previousNet.up && net.down >= previousNet.down {
                    up = Double(net.up - previousNet.up) / dt
                    down = Double(net.down - previousNet.down) / dt
                }
            }

            let sample = Reading(
                cpuPercent: cpu,
                memoryUsed: used,
                memoryTotal: total,
                diskFree: Int64(values?.volumeAvailableCapacityForImportantUsage ?? 0),
                diskTotal: Int64(values?.volumeTotalCapacity ?? 0),
                battery: Self.batteryInfo(),
                netUp: up,
                netDown: down,
                uptime: ProcessInfo.processInfo.systemUptime
            )

            await MainActor.run {
                guard let self else { return }
                self.lastNet = (net.up, net.down, now)
                if hasTicks { self.lastCPUTicks = (busyTicks, totalTicks) }

                var history = self.cpuHistory
                history.append(sample.cpuPercent)
                if history.count > 40 { history.removeFirst(history.count - 40) }
                self.cpuHistory = history

                // Only trigger SwiftUI gauge invalidations when visible rounded metrics changed
                let meaningfullyChanged =
                    self.reading.diskTotal == 0
                    || Int(sample.cpuPercent.rounded()) != Int(self.reading.cpuPercent.rounded())
                    || Int(sample.memoryPercent.rounded()) != Int(self.reading.memoryPercent.rounded())
                    || Int(sample.diskPercent.rounded()) != Int(self.reading.diskPercent.rounded())
                    || sample.battery != self.reading.battery
                    || Int(sample.netDown / 1024) != Int(self.reading.netDown / 1024)
                    || Int(sample.netUp / 1024) != Int(self.reading.netUp / 1024)

                if meaningfullyChanged {
                    self.reading = sample
                }
            }
        }
    }

    nonisolated private static func batteryInfo() -> Battery? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let charging = desc[kIOPSIsChargingKey] as? Bool ?? false
            let onAC = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let minutesKey = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let minutes = (desc[minutesKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
            return Battery(
                percent: Int((Double(current) / Double(max) * 100).rounded()),
                isCharging: charging,
                onACPower: onAC,
                minutesRemaining: minutes
            )
        }
        return nil
    }

    nonisolated private static func networkCounters() -> (up: UInt64, down: UInt64) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return (0, 0) }
        defer { freeifaddrs(head) }
        var up: UInt64 = 0, down: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let ifa = entry.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               let namePtr = ifa.ifa_name,
               namePtr[0] == 101 && namePtr[1] == 110, // "en"
               let data = ifa.ifa_data?.assumingMemoryBound(to: if_data.self) {
                up += UInt64(data.pointee.ifi_obytes)
                down += UInt64(data.pointee.ifi_ibytes)
            }
            cursor = ifa.ifa_next
        }
        return (up, down)
    }
}
