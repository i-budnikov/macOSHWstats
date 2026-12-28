import Foundation
import HWCore
import Observation
import ServiceManagement

@MainActor @Observable
final class HelperClient {
    private(set) var status = SMAppService.daemon(plistName: HelperService.plistName).status
    private(set) var isPurging = false
    private(set) var purgeResult: String?
    private(set) var manualFraction = 0.5
    private var fanStatus = FanStatus(mode: .auto)
    private var requestedMode: FanMode?
    private var errorMessage: String?

    @ObservationIgnored private let service = SMAppService.daemon(plistName: HelperService.plistName)
    @ObservationIgnored private var connection: NSXPCConnection?
    @ObservationIgnored private var runningCalls = 0
    @ObservationIgnored private var requests = 0

    var mode: FanMode { requestedMode ?? fanStatus.mode }
    /// What the helper last reported, without the pending request.
    var confirmedMode: FanMode { fanStatus.mode }
    var message: String? { errorMessage ?? fanStatus.message?.text }
    var isRegistered: Bool { status == .enabled || status == .requiresApproval }

    func refresh() {
        status = service.status
        errorMessage = nil
    }

    /// Registers the daemon, or leads the user to the approval switch.
    func enable() {
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        var failure: (any Error)?
        do { try service.register() } catch { failure = error }
        refresh()
        // Registration "fails" while approval is pending; the status says so.
        if let failure, !isRegistered {
            errorMessage = String(localized: "Couldn’t install the helper: \(failure.localizedDescription)")
        }
    }

    func unregister() async {
        if fanStatus.mode != .auto { await setFanMode(.auto) }
        do {
            try await service.unregister()
            drop()
            fanStatus = FanStatus(mode: .auto)
            refresh()
        } catch {
            refresh()
            errorMessage = String(localized: "Couldn’t turn off manual control: \(error.localizedDescription)")
        }
    }

    func setFanMode(_ mode: FanMode) async {
        guard let data = try? JSONEncoder().encode(mode) else { return }
        if case let .manual(fraction) = mode { manualFraction = fraction }
        requests += 1
        let request = requests
        requestedMode = mode
        errorMessage = nil
        let reply: Data?? = await call { $0.setFanMode(data, reply: $1) }
        let fresh = await fetchStatus()
        // A newer request owns the UI from here on.
        guard request == requests else { return }
        requestedMode = nil
        if let fresh { fanStatus = fresh }
        switch reply {
        case let .some(error): errorMessage = error.map { HelperMessage(reply: $0).text }
        case .none: errorMessage = String(localized: "The helper isn’t responding")
        }
        releaseIfIdle()
    }

    func poll() async {
        guard fanStatus.mode != .auto, requestedMode == nil else { return }
        let request = requests
        guard let fresh = await fetchStatus(), request == requests else { return }
        // An old refusal must not hide why the helper has just changed the mode.
        if fresh.mode != fanStatus.mode { errorMessage = nil }
        fanStatus = fresh
        releaseIfIdle()
    }

    func purge() async {
        refresh()
        guard status == .enabled else { return enable() }
        guard !isPurging else { return }
        isPurging = true
        let before = MemoryReading.current()?.cached
        let reply: Data?? = await call { $0.purge(reply: $1) }
        let after = MemoryReading.current()?.cached
        isPurging = false
        switch reply {
        case .none: purgeResult = String(localized: "no response", comment: "The helper did not answer the purge request")
        case let .some(.some(error)): purgeResult = HelperMessage(reply: error).text
        case .some(.none):
            let freed = before.flatMap { before in after.map { before > $0 ? before - $0 : 0 } } ?? 0
            purgeResult = String(localized: "freed \(decimal(Double(freed) / 1_073_741_824)) GB")
        }
        releaseIfIdle()
        try? await Task.sleep(for: .seconds(5))
        purgeResult = nil
    }

    private func fetchStatus() async -> FanStatus? {
        let data: Data?? = await call { $0.fanStatus(reply: $1) }
        return data?.flatMap { try? JSONDecoder().decode(FanStatus.self, from: $0) }
    }

    /// Returns nil when the helper could not be reached.
    private func call<Reply: Sendable>(
        _ body: (any HelperProtocol, @escaping @Sendable (Reply) -> Void) -> Void
    ) async -> Reply? {
        guard let connection = connect() else { return nil }
        runningCalls += 1
        defer { runningCalls -= 1 }
        return await withCheckedContinuation { continuation in
            // XPC calls exactly one of the error handler and the reply block, off the main thread.
            let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable _ in
                continuation.resume(returning: nil)
            }
            guard let helper = proxy as? any HelperProtocol else { return continuation.resume(returning: nil) }
            body(helper) { @Sendable reply in continuation.resume(returning: reply) }
        }
    }

    private func connect() -> NSXPCConnection? {
        if let connection { return connection }
        guard let requirement = HelperService.peerRequirement(identifier: HelperService.helperIdentifier) else {
            errorMessage = String(localized: "The app isn’t signed by a developer team")
            return nil
        }
        let connection = NSXPCConnection(machServiceName: HelperService.machService, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: (any HelperProtocol).self)
        connection.setCodeSigningRequirement(requirement)
        let id = ObjectIdentifier(connection)
        let lost: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in self?.connectionLost(id) }
        }
        connection.invalidationHandler = lost
        connection.interruptionHandler = lost
        connection.resume()
        self.connection = connection
        return connection
    }

    private func connectionLost(_ id: ObjectIdentifier) {
        guard let connection, ObjectIdentifier(connection) == id else { return }
        drop()
        // The helper restores automatic control whenever its client goes away.
        if fanStatus.mode != .auto {
            fanStatus = FanStatus(mode: .auto, message: .connectionLost)
        }
    }

    private func releaseIfIdle() {
        if runningCalls == 0, fanStatus.mode == .auto, requestedMode == nil { drop() }
    }

    private func drop() {
        let old = connection
        connection = nil
        old?.invalidate()
    }
}
