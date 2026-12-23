import Foundation
import HWCore

private final class Session: NSObject, HelperProtocol, Sendable {
    let service: FanService
    let client: ObjectIdentifier

    init(service: FanService, client: ObjectIdentifier) {
        self.service = service
        self.client = client
    }

    func setFanMode(_ data: Data, reply: @escaping @Sendable (String?) -> Void) {
        service.enqueue { [client] in reply($0.setFanMode(data, client: client)) }
    }

    func fanStatus(reply: @escaping @Sendable (Data?) -> Void) {
        service.enqueue { reply($0.status()) }
    }

    func purge(reply: @escaping @Sendable (String?) -> Void) {
        service.enqueue { $0.purge(reply: reply) }
    }
}

private final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    let service: FanService

    init(service: FanService) {
        self.service = service
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let client = ObjectIdentifier(connection)
        connection.exportedInterface = NSXPCInterface(with: (any HelperProtocol).self)
        connection.exportedObject = Session(service: service, client: client)
        let gone: @Sendable () -> Void = { [service] in service.enqueue { $0.disconnected(client) } }
        connection.invalidationHandler = gone
        connection.interruptionHandler = gone
        service.enqueue { $0.connected(client) }
        connection.resume()
        return true
    }
}

@main
enum Helper {
    static func main() {
        // Exit successfully on a broken signature, so that launchd does not restart in a loop.
        guard let requirement = HelperService.peerRequirement(identifier: HelperService.appIdentifier) else {
            fail("no team identifier in own signature, refusing to listen", code: 0)
        }
        guard getuid() == 0 else { fail("must run as root (launched by launchd)", code: 1) }
        let service: FanService
        do { service = try FanService() } catch { fail("SMC unavailable: \(error)", code: 1) }
        service.queue.sync { service.assumeIsolated { $0.start() } }

        let delegate = ListenerDelegate(service: service)
        let listener = NSXPCListener(machServiceName: HelperService.machService)
        listener.setConnectionCodeSigningRequirement(requirement)
        listener.delegate = delegate
        listener.resume()
        withExtendedLifetime((listener, delegate)) { dispatchMain() }
    }

    private static func fail(_ reason: String, code: Int32) -> Never {
        log.error("\(reason, privacy: .public)")
        FileHandle.standardError.write(Data("HWStatsHelper: \(reason)\n".utf8))
        exit(code)
    }
}
