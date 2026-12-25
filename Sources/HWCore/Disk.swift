import Foundation
import IOKit

public struct DiskReading: Sendable, Equatable {
    public let total: Int64?
    public let available: Int64?
    public let readBytesPerSecond: Double?
    public let writeBytesPerSecond: Double?
}

struct DiskCounters: Sendable, Equatable {
    let read: UInt64
    let written: UInt64
}

struct DiskRate: Sendable, Equatable {
    let read: Double
    let write: Double

    /// Compares drive by drive, so attaching or removing a disk does not distort the totals.
    init?(previous: [UInt64: DiskCounters], current: [UInt64: DiskCounters], seconds: Double) {
        guard seconds > 0 else { return nil }
        var read: UInt64 = 0
        var written: UInt64 = 0
        for (id, new) in current {
            guard let old = previous[id] else { continue }
            if new.read > old.read { read += new.read - old.read }
            if new.written > old.written { written += new.written - old.written }
        }
        self.read = Double(read) / seconds
        write = Double(written) / seconds
    }
}

private func isDiskImage(_ service: io_service_t) -> Bool {
    let characteristics = IORegistryEntrySearchCFProperty(
        service, kIOServicePlane, "Protocol Characteristics" as CFString, kCFAllocatorDefault,
        IOOptionBits(kIORegistryIterateParents | kIORegistryIterateRecursively)
    ) as? [String: Any]
    return characteristics?["Physical Interconnect"] as? String == "Virtual Interface"
}

/// `imageCache` remembers, by registry entry ID, which drives are disk images: the parent search is not free.
func readDiskCounters(imageCache: inout [UInt64: Bool]) -> [UInt64: DiskCounters] {
    var result: [UInt64: DiskCounters] = [:]
    var present: [UInt64: Bool] = [:]
    forEachService("IOBlockStorageDriver") { service in
        var id: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else { return }
        let isImage = imageCache[id] ?? isDiskImage(service)
        present[id] = isImage
        // Disk images would count the same I/O twice.
        guard !isImage,
              let statistics = property(service, "Statistics"),
              let read = statistics["Bytes (Read)"] as? NSNumber,
              let written = statistics["Bytes (Write)"] as? NSNumber
        else { return }
        result[id] = DiskCounters(read: read.uint64Value, written: written.uint64Value)
    }
    imageCache = present
    return result
}

func readDiskCapacity() -> (total: Int64?, available: Int64?) {
    // A new URL every time: resource values are cached on the instance.
    let url = URL(filePath: "/System/Volumes/Data")
    let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
    return (values?.volumeTotalCapacity.map(Int64.init), values?.volumeAvailableCapacityForImportantUsage)
}
