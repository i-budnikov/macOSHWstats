import HWCore
import Observation

@MainActor @Observable
final class StatsStore {
    private(set) var snapshot: HardwareSnapshot?
    private(set) var cpuHistory: [Double] = []
    private(set) var gpuHistory: [Double] = []

    let helper = HelperClient()

    @ObservationIgnored private let sampler = Task.detached { HardwareSampler() }
    @ObservationIgnored private var sampling: Task<Void, Never>?

    func start() {
        sampling?.cancel()
        sampling = Task {
            let sampler = await sampler.value
            while !Task.isCancelled {
                record(await sampler.sample())
                try? await Task.sleep(for: .seconds(2), tolerance: .seconds(0.2))
            }
        }
    }

    func stop() {
        sampling?.cancel()
    }

    private func record(_ snapshot: HardwareSnapshot) {
        self.snapshot = snapshot
        append(snapshot.cpuLoad, to: &cpuHistory)
        append(snapshot.gpuLoad, to: &gpuHistory)
        Task { await helper.poll() }
    }

    private func append(_ value: Double?, to history: inout [Double]) {
        guard let value else { return }
        history.append(value)
        if history.count > 60 { history.removeFirst() }
    }
}
