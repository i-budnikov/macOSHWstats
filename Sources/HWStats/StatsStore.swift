import HWCore
import Observation

@MainActor @Observable
final class StatsStore {
    private(set) var snapshot: HardwareSnapshot?
    private(set) var cpuHistory: [Double] = []
    private(set) var gpuHistory: [Double] = []
    /// Received bytes per second.
    private(set) var networkHistory: [Double] = []

    let helper = HelperClient()
    let alerts = AlertCenter()

    @ObservationIgnored var isPanelOpen = false {
        didSet { if isPanelOpen, !oldValue { refreshDetails() } }
    }

    @ObservationIgnored private let sampler = Task.detached { HardwareSampler() }
    @ObservationIgnored private var sampling: Task<Void, Never>?

    func start() {
        sampling?.cancel()
        sampling = Task {
            let sampler = await sampler.value
            while !Task.isCancelled {
                record(await sampler.sample(detailed: isPanelOpen))
                try? await Task.sleep(for: .seconds(2), tolerance: .seconds(isPanelOpen ? 0.2 : 0.5))
            }
        }
    }

    func stop() {
        sampling?.cancel()
    }

    /// Not a whole sample: rates over a few milliseconds would be noise.
    private func refreshDetails() {
        Task {
            let details = await sampler.value.details()
            snapshot?.apply(details)
        }
    }

    private func record(_ snapshot: HardwareSnapshot) {
        self.snapshot = snapshot
        append(snapshot.cpuLoad, to: &cpuHistory)
        append(snapshot.gpuLoad, to: &gpuHistory)
        append(snapshot.network.receivedBytesPerSecond, to: &networkHistory)
        alerts.process(snapshot)
        Task { await helper.poll() }
    }

    private func append(_ value: Double?, to history: inout [Double]) {
        guard let value else { return }
        history.append(value)
        if history.count > 60 { history.removeFirst() }
    }
}
