import Foundation

/// The interface language as the app's own `AppleLanguages` default states it, which is also
/// what the per-app setting in System Settings writes.
public enum LanguageChoice: Sendable, Equatable {
    case system, english, russian

    /// Nil for a language the app has no translation for.
    public init?(stored languages: [String]?) {
        guard let first = languages?.first else {
            self = .system
            return
        }
        switch Locale.Language(identifier: first).languageCode {
        case .english: self = .english
        case .russian: self = .russian
        default: return nil
        }
    }

    /// Nil means the key is to be removed.
    public var stored: [String]? {
        switch self {
        case .system: nil
        case .english: ["en"]
        case .russian: ["ru"]
        }
    }
}
