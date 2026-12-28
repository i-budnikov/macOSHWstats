import Foundation
import HWCore

/// The language the interface is shown in, so that decimal separators match the text.
let uiLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")

func decimal(_ value: Double?) -> String {
    value?.formatted(.number.precision(.fractionLength(1)).locale(uiLocale)) ?? "—"
}

// Numbers go in as strings: interpolated integers would get grouping separators.
extension HelperMessage {
    var text: String {
        func whole(_ value: Double) -> String { String(Int(value.rounded())) }
        return switch self {
        case .noTemperatureToEnter:
            String(localized: "Can’t read temperature sensors, mode not turned on")
        case let .tooHotToEnter(cpu, limit):
            String(localized: "CPU at \(whole(cpu))°: available only below \(whole(limit))°")
        case .temperatureLost:
            String(localized: "Can’t read temperature sensors. Fans are back on Auto")
        case let .overheated(cpu):
            String(localized: "CPU reached \(whole(cpu))°. Fans are back on Auto")
        case let .cooledDown(cpu):
            String(localized: "CPU cooled to \(whole(cpu))°. Fans are back on Auto")
        case .systemTookControl:
            String(localized: "macOS took back control of the fans")
        case .slept:
            String(localized: "Your Mac went to sleep. Fans are back on Auto")
        case .connectionLost:
            String(localized: "Lost connection to the helper. Fans are on Auto")
        case .unknownMode:
            String(localized: "Unknown mode")
        case .connectionClosed:
            String(localized: "Connection closed")
        case .restoreFailed:
            String(localized: "Couldn’t switch back to Auto, retrying")
        case .noFans:
            String(localized: "No fans found")
        case .invalidSpeed:
            String(localized: "Invalid fan speed")
        case let .unreadableKey(key):
            String(localized: "Couldn’t read \(key) from the SMC")
        case let .smcRejected(code):
            String(localized: "The SMC rejected the write (code 0x\(String(code, radix: 16)))")
        case .controlFailed:
            String(localized: "Couldn’t control the fans")
        case .purgeBusy:
            String(localized: "Already clearing")
        case .purgeFailed:
            String(localized: "Couldn’t clear cache")
        case .purgeNotStarted:
            String(localized: "Couldn’t start purge")
        case .unreadableReply:
            String(localized: "Couldn’t read the helper’s reply")
        }
    }
}
