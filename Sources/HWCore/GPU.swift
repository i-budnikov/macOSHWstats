import Foundation
import IOKit

func readGPULoad() -> Double? {
    var load: Double?
    forEachService("IOAccelerator") { service in
        guard let percent = property(service, "PerformanceStatistics")?["Device Utilization %"] as? NSNumber
        else { return }
        load = max(load ?? 0, min(max(percent.doubleValue / 100, 0), 1))
    }
    return load
}
