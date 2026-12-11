import Foundation
import ScanningCore
import ToolkitShims

public struct RunningProcess: Identifiable, Hashable, Sendable {
    public let pid: Int32
    public let path: String
    public let name: String
    public let memoryBytes: Int64
    public let cpuPercent: Double
    public let totalCpuSeconds: Double
    public let isApple: Bool

    public init(
        pid: Int32, path: String, name: String, memoryBytes: Int64,
        cpuPercent: Double, totalCpuSeconds: Double, isApple: Bool
    ) {
        self.pid = pid
        self.path = path
        self.name = name
        self.memoryBytes = memoryBytes
        self.cpuPercent = cpuPercent
        self.totalCpuSeconds = totalCpuSeconds
        self.isApple = isApple
    }

    public var id: Int32 { pid }
}

public struct HeavyConsumersSnapshot: Sendable {
    public let processes: [RunningProcess]
    public let collectedAt: Date

    public init(processes: [RunningProcess], collectedAt: Date) {
        self.processes = processes
        self.collectedAt = collectedAt
    }
}

public enum ProcessScanner {
    public static let coreCount = max(ProcessInfo.processInfo.activeProcessorCount, 1)

    /// Samples live processes. When a previous snapshot is given, CPU% is
    /// derived from the cpu-time delta between samples; otherwise 0.
    public static func sample(
        previous: HeavyConsumersSnapshot?,
        sink: ProgressSink
    ) async -> HeavyConsumersSnapshot {
        let maxPids: Int32 = 4096
        var pids = [pid_t](repeating: 0, count: Int(maxPids))
        let count = Int(pids.withUnsafeMutableBufferPointer { buffer -> Int32 in
            ToolkitLivePids(buffer.baseAddress, maxPids)
        })
        guard count > 0 else {
            return HeavyConsumersSnapshot(processes: [], collectedAt: Date())
        }
        let window: Double = previous.map { max(Date().timeIntervalSince($0.collectedAt), 0.25) } ?? 0

        var processes: [RunningProcess] = []
        processes.reserveCapacity(count)
        let visible = Double(count)
        let previousSamples = Dictionary(
            uniqueKeysWithValues: (previous?.processes ?? []).map { ($0.pid, $0) }
        )

        for index in 0..<count {
            let pid = pids[index]
            if pid == ProcessInfo.processInfo.processIdentifier { continue }
            if index % 128 == 0 {
                await sink.report(Double(index) / visible, "Inspecting running processes…")
            }
            var pathBuffer = [UInt8](repeating: 0, count: 4096)
            let hasPath = pathBuffer.withUnsafeMutableBytes { raw -> Bool in
                guard let base = raw.baseAddress?.assumingMemoryBound(to: CChar.self) else { return false }
                return ToolkitProcPath(pid, base, 4096) == 1
            }
            guard hasPath else { continue }

            let len = pathBuffer.firstIndex(of: 0) ?? pathBuffer.count
            let path = String(decoding: pathBuffer[..<len], as: UTF8.self)
            guard path.hasPrefix("/") else { continue }

            var cpuSeconds = 0.0
            var memoryBytes = 0.0
            let hasUsage = withUnsafeMutablePointer(to: &cpuSeconds) { cpuPtr in
                withUnsafeMutablePointer(to: &memoryBytes) { memPtr in
                    ToolkitProcUsage(pid, cpuPtr, memPtr) == 1
                }
            }
            guard hasUsage else { continue }

            let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            let previousSample = previousSamples[pid]
            let cpuPercent: Double
            if let previousSample, window > 0 {
                let deltaSeconds = max(cpuSeconds - previousSample.totalCpuSeconds, 0)
                cpuPercent = min(deltaSeconds / window * 100 / Double(coreCount), 999)
            } else {
                cpuPercent = 0
            }

            processes.append(RunningProcess(
                pid: pid,
                path: path,
                name: name,
                memoryBytes: Int64(memoryBytes),
                cpuPercent: cpuPercent,
                totalCpuSeconds: cpuSeconds,
                isApple: path.hasPrefix("/System/") || path.hasPrefix("/usr/") || path.hasPrefix("/Library/Apple/")
            ))
        }

        processes.sort { $0.cpuPercent != $1.cpuPercent ? $0.cpuPercent > $1.cpuPercent : $0.memoryBytes > $1.memoryBytes }
        await sink.report(1, "Inspecting running processes…")
        return HeavyConsumersSnapshot(processes: processes, collectedAt: Date())
    }

    /// Wall-clock seconds the caller should wait between samples for CPU% math.
    public static let interval: Double = 1.0

    public static func terminate(pid: Int32, forced: Bool) -> Bool {
        forced ? ToolkitTerminateForced(pid) == 1 : ToolkitTerminate(pid) == 1
    }

    public static func isAlive(pid: Int32) -> Bool {
        ToolkitProcessExists(pid) == 1
    }
}
