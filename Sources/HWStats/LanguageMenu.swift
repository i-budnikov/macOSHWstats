import AppKit
import HWCore
import SwiftUI

struct LanguageMenu: View {
    var body: some View {
        // Optional, so that a language the app does not have ticks nothing.
        Picker("Language", selection: Binding(get: { current }, set: select)) {
            Text("System Default").tag(LanguageChoice?.some(.system))
            Text(verbatim: "English").tag(LanguageChoice?.some(.english))
            Text(verbatim: "Русский").tag(LanguageChoice?.some(.russian))
        }
        .pickerStyle(.menu)
    }

    private static let key = "AppleLanguages"

    /// Only the app's own domain: the usual lookup would fall through to the system's list.
    private var current: LanguageChoice? {
        let domain = Bundle.main.bundleIdentifier.flatMap(UserDefaults.standard.persistentDomain(forName:))
        return LanguageChoice(stored: domain?[Self.key] as? [String])
    }

    private func select(_ choice: LanguageChoice?) {
        guard let choice, choice != current else { return }
        if let languages = choice.stored {
            UserDefaults.standard.set(languages, forKey: Self.key)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.key)
        }
        relaunch()
    }

    /// The language is fixed at launch. This instance leaving returns manually set fans to Auto.
    private func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            Task { @MainActor in
                if let error {
                    NSLog("Relaunch failed: %@", String(describing: error))
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }
}
