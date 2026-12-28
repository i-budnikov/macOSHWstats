import Foundation
import Security

public enum HelperService {
    public static let machService = "com.ivanbudnikov.hwstats.helper"
    public static let plistName = "com.ivanbudnikov.hwstats.helper.plist"
    public static let appIdentifier = "com.ivanbudnikov.hwstats"
    public static let helperIdentifier = "com.ivanbudnikov.hwstats.helper"

    /// Requirement for a peer signed by the same team as this process; nil if this process has no team.
    public static func peerRequirement(identifier: String) -> String? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
        else { return nil }
        return "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
    }
}

@objc public protocol HelperProtocol {
    /// `data` is a JSON `FanMode`; the reply is a JSON `HelperMessage` on failure, nil on success.
    func setFanMode(_ data: Data, reply: @escaping @Sendable (Data?) -> Void)
    /// The reply is a JSON `FanStatus`.
    func fanStatus(reply: @escaping @Sendable (Data?) -> Void)
    /// Replies as `setFanMode` does.
    func purge(reply: @escaping @Sendable (Data?) -> Void)
}
