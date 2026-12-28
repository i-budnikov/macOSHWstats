import Foundation

/// What the fan and purge controls have to tell the user. The root helper does not know the user's
/// language, so it sends the case and the app words it.
public enum HelperMessage: Codable, Equatable, Sendable {
    // A mode is refused.
    case noTemperatureToEnter
    case tooHotToEnter(cpu: Double, limit: Double)
    // The fans return to automatic control.
    case temperatureLost
    case overheated(cpu: Double)
    case cooledDown(cpu: Double)
    case systemTookControl
    case slept
    case connectionLost
    // A request fails.
    case unknownMode
    case connectionClosed
    case restoreFailed
    case noFans
    case invalidSpeed
    case unreadableKey(String)
    case smcRejected(code: UInt8)
    case controlFailed
    case purgeBusy
    case purgeFailed
    case purgeNotStarted
    case unreadableReply

    /// An error reply that cannot be read is still an error.
    public init(reply: Data) {
        self = (try? JSONDecoder().decode(HelperMessage.self, from: reply)) ?? .unreadableReply
    }

    /// Never fails: empty data reads back as `unreadableReply`, not as success.
    public var reply: Data { (try? JSONEncoder().encode(self)) ?? Data() }
}
