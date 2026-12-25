import AppKit
import HWCore
import Observation
import SwiftUI
import UserNotifications

struct AlertContent: Equatable {
    let kind: HardwareAlert
    let title: String
    let value: String
    let advice: String

    var symbol: String {
        switch kind {
        case .cpuHot: "cpu"
        case .gpuHot: "display"
        case .batteryHot: "battery.100percent"
        case .memoryFull: "memorychip"
        }
    }

    var color: Color {
        switch kind {
        case .cpuHot, .gpuHot: .red
        case .batteryHot, .memoryFull: .orange
        }
    }

    init(_ kind: HardwareAlert, snapshot: HardwareSnapshot?) {
        func degrees(_ value: Double?) -> String { "\(Int((value ?? 0).rounded()))°" }
        self.kind = kind
        switch kind {
        case .cpuHot:
            title = "Процессор перегрет"
            value = "Средняя температура \(degrees(snapshot?.cpuTemp?.average))"
            advice = "Проверьте, какая программа его нагружает."
        case .gpuHot:
            title = "Видеокарта перегрета"
            value = "Средняя температура \(degrees(snapshot?.gpuTemp?.average))"
            advice = "Проверьте, какая программа её нагружает."
        case .batteryHot:
            title = "Батарея перегрета"
            value = "Температура \(degrees(snapshot?.batteryTemp))"
            advice = "Дайте Mac остыть."
        case .memoryFull:
            let used = (Double(snapshot?.memory?.used ?? 0) / 1_073_741_824)
                .formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "ru_RU")))
            title = "Память почти заполнена"
            value = "Занято \(used) из \((snapshot?.memory?.total ?? 0) / 1_073_741_824) ГБ"
            advice = "Закройте ненужные программы."
        }
    }

    /// What "show an example" presents.
    init(sampleTitle: String) {
        kind = .cpuHot
        title = sampleTitle
        value = "Средняя температура 92°"
        advice = "Проверьте, какая программа его нагружает."
    }
}

struct AlertBanner: View {
    let alert: AlertContent
    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: alert.symbol)
                .font(.system(size: 22))
                .foregroundStyle(alert.color)
                .symbolEffect(.bounce, value: hasAppeared)
            VStack(alignment: .leading, spacing: 1) {
                Text(alert.title).font(.system(size: 13, weight: .bold))
                Text(alert.value).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .onAppear { hasAppeared = !reduceMotion }
    }
}

/// Watches the samples and tells the user, by system notification and by the notch banner.
@MainActor @Observable
final class AlertCenter: NSObject, UNUserNotificationCenterDelegate {
    private static let enabledKey = "alertsEnabled"

    var isEnabled = UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { requestAuthorization() }
        }
    }
    private(set) var isDenied = false
    @ObservationIgnored var showBanner: ((AlertContent) -> Void)?
    @ObservationIgnored var closePanel: (() -> Void)?

    @ObservationIgnored private var monitor = AlertMonitor()
    @ObservationIgnored private var isRequesting = false
    // The notification center traps in a process that is not an app bundle.
    @ObservationIgnored private let center: UNUserNotificationCenter? =
        Bundle.main.bundleIdentifier == nil ? nil : .current()

    func start() {
        center?.delegate = self
        if isEnabled { requestAuthorization() }
    }

    func process(_ snapshot: HardwareSnapshot) {
        let alerts = monitor.update(
            cpu: snapshot.cpuTemp?.average, gpu: snapshot.gpuTemp?.average, battery: snapshot.batteryTemp,
            memory: snapshot.memory, at: ProcessInfo.processInfo.systemUptime
        )
        guard isEnabled else { return }
        for alert in alerts { present(AlertContent(alert, snapshot: snapshot)) }
    }

    func showSample() {
        closePanel?()
        present(AlertContent(sampleTitle: "Пример: процессор перегрет"))
    }

    func refreshAuthorization() {
        guard let center else { return }
        Task { isDenied = await center.notificationSettings().authorizationStatus == .denied }
    }

    func openSystemSettings() {
        let address = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id="
            + (Bundle.main.bundleIdentifier ?? "")
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// Asks the user only while they have not answered yet.
    private func requestAuthorization() {
        guard let center, !isRequesting else { return }
        isRequesting = true
        Task {
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                do {
                    _ = try await center.requestAuthorization(options: [.alert, .sound])
                } catch {
                    NSLog("Notification authorization failed: %@", String(describing: error))
                }
            }
            isRequesting = false
            refreshAuthorization()
        }
    }

    private func present(_ alert: AlertContent) {
        showBanner?(alert)
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = "\(alert.value). \(alert.advice)"
        content.sound = .default
        // A repeat of the same kind replaces the earlier one.
        center.add(UNNotificationRequest(identifier: "\(alert.kind)", content: content, trigger: nil))
    }
}
