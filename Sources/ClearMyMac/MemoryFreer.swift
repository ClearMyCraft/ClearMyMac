import Darwin
import Foundation

/// Frees RAM in place, the way a memory cleaner without root can: it briefly
/// asks for a large block of memory, which makes macOS hand back cached and
/// inactive pages and trim what it holds, then gives the block straight back.
///
/// The ask is capped so it never pushes other apps' live data into swap:
/// it stops as soon as macOS starts compressing more than a little extra, or
/// when free + reclaimable memory runs low.
enum MemoryFreer {
    struct Stats {
        var free: Int64
        var inactive: Int64
        var purgeable: Int64
        var compressed: Int64
        var used: Int64 // active + wired + compressed — what the app shows as "Used"
    }

    static func stats() -> Stats? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Int64(sysconf(_SC_PAGESIZE))
        return Stats(
            free: Int64(info.free_count) * page,
            inactive: Int64(info.inactive_count) * page,
            purgeable: Int64(info.purgeable_count) * page,
            compressed: Int64(info.compressor_page_count) * page,
            used: (Int64(info.active_count) + Int64(info.wire_count) + Int64(info.compressor_page_count)) * page
        )
    }

    /// Runs one pass and returns how much "Used" memory dropped (never negative).
    /// Call off the main thread; takes a few seconds.
    static func freeUp(progress: @Sendable (Double) -> Void = { _ in }) -> Int64 {
        guard let before = stats() else { return 0 }
        let chunk = 256 << 20
        let page = Int(sysconf(_SC_PAGESIZE))
        // Free pages plus most of the cache macOS can drop without touching anyone's data.
        let target = before.free + before.inactive * 6 / 10 + before.purgeable
        let compressionBudget: Int64 = 512 << 20
        var blocks: [UnsafeMutableRawPointer] = []
        var taken: Int64 = 0

        while taken < target {
            guard let block = mmap(nil, chunk, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0),
                  block != MAP_FAILED else { break }
            // Touch every page so the memory is really handed to us.
            var offset = 0
            while offset < chunk {
                block.storeBytes(of: 1, toByteOffset: offset, as: UInt8.self)
                offset += page
            }
            blocks.append(block)
            taken += Int64(chunk)
            progress(min(Double(taken) / Double(max(target, 1)), 1) * 0.9)

            guard let now = stats() else { break }
            if now.compressed - before.compressed > compressionBudget { break }
            if now.free < 300 << 20 && now.inactive < 300 << 20 { break }
        }

        for block in blocks { munmap(block, chunk) }
        // Let the counters settle before measuring.
        Thread.sleep(forTimeInterval: 1.2)
        progress(1)
        guard let after = stats() else { return 0 }
        return max(0, before.used - after.used)
    }
}
