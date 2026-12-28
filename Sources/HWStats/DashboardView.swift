import HWCore
import ServiceManagement
import SwiftUI

struct DashboardView: View {
    let store: StatsStore
    let notchSize: CGSize

    var body: some View {
        let snapshot = store.snapshot
        VStack(spacing: 8) {
            HeaderStrip(snapshot: snapshot, notchSize: notchSize, helper: store.helper, alerts: store.alerts)
            HStack(spacing: 8) {
                LoadTile(title: String(localized: "CPU"), load: snapshot?.cpuLoad, temperature: snapshot?.cpuTemp, history: store.cpuHistory)
                LoadTile(title: String(localized: "GPU"), load: snapshot?.gpuLoad, temperature: snapshot?.gpuTemp, history: store.gpuHistory)
                MemoryTile(memory: snapshot?.memory, helper: store.helper)
                DiskTile(disk: snapshot?.disk)
                NetworkTile(network: snapshot?.network, history: store.networkHistory)
            }
            .frame(height: 138)
            FanSection(fans: snapshot?.fans, helper: store.helper)
        }
        .onAppear {
            store.helper.refresh()
            store.alerts.refreshAuthorization()
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
    }
}

private struct HeaderStrip: View {
    let snapshot: HardwareSnapshot?
    let notchSize: CGSize
    let helper: HelperClient
    let alerts: AlertCenter

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Circle().fill(thermal.color).frame(width: 8, height: 8)
                    Text(thermal.title)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Thermal state: \(thermal.title)")
                if let temperature = snapshot?.batteryTemp { BatteryLabel(temperature: temperature) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: notchSize.width > 0 ? notchSize.width + 12 : 0, height: 1)

            HStack(spacing: 10) {
                Text("\(decimal(snapshot?.watts)) W")
                    .accessibilityLabel("Power draw \(decimal(snapshot?.watts)) watts")
                SettingsMenu(helper: helper, alerts: alerts)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .medium))
        .frame(height: max(notchSize.height, 32))
    }

    private var thermal: (title: String, color: Color) {
        switch snapshot?.thermalState {
        case .nominal: (String(localized: "Normal", comment: "Thermal state"), .green)
        case .fair: (String(localized: "Warm", comment: "Thermal state"), .yellow)
        case .serious: (String(localized: "Hot", comment: "Thermal state"), .orange)
        case .critical: (String(localized: "Critical", comment: "Thermal state"), .red)
        default: ("—", .gray)
        }
    }
}

private struct BatteryLabel: View {
    let temperature: Double

    var body: some View {
        let isHot = temperature >= AlertMonitor.batteryHotAt
        HStack(spacing: 4) {
            Image(systemName: isHot ? "exclamationmark.triangle.fill" : "battery.100percent")
            Text(degrees(temperature))
        }
        .foregroundStyle(isHot ? .orange : .primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery temperature: \(degrees(temperature))")
    }
}

private struct SettingsMenu: View {
    let helper: HelperClient
    @Bindable var alerts: AlertCenter
    @State private var status = SMAppService.mainApp.status

    var body: some View {
        Menu {
            Toggle("Launch at Login", isOn: Binding(get: { status == .enabled }, set: setLaunchAtLogin))
            if status == .requiresApproval {
                Button("Allow in System Settings…") { SMAppService.openSystemSettingsLoginItems() }
            }
            LanguageMenu()
            Divider()
            Toggle("Overheating and Memory Alerts", isOn: $alerts.isEnabled)
            Button("Show Sample Alert") { alerts.showSample() }
            if alerts.isDenied {
                Button("Allow Notifications in System Settings…") { alerts.openSystemSettings() }
            }
            Divider()
            if helper.isRegistered {
                Button("Turn Off Manual Control…", action: confirmDisablingControl)
                Divider()
            }
            Button("Quit") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "gearshape.fill")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Settings")
    }

    private func confirmDisablingControl() {
        // The notch panel sits above modal windows and would cover the question.
        alerts.closePanel?()
        Task {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = String(localized: "Turn off manual control?")
            alert.informativeText = String(localized: """
                macOS will control the fans again, and clearing the cache won’t be available. \
                Readings stay. You can turn control back on in the panel.
                """)
            alert.addButton(withTitle: String(localized: "Turn Off", comment: "Button confirming that manual control goes"))
            alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            await helper.unregister()
            // The panel is closed, and opening it clears the error.
            if helper.isRegistered, let message = helper.message {
                let failure = NSAlert()
                failure.messageText = message
                failure.runModal()
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Launch at login failed: %@", String(describing: error))
        }
        status = SMAppService.mainApp.status
    }
}

private struct Tile<Content: View, Footer: View>: View {
    let title: String
    let summary: String
    @ViewBuilder let content: Content
    /// Stays outside the combined accessibility element, so that controls remain reachable.
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                content
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(title): \(summary)"))
            footer
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
    }
}

extension Tile where Footer == EmptyView {
    init(title: String, summary: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, summary: summary, content: content) { EmptyView() }
    }
}

private struct LoadTile: View {
    let title: String
    let load: Double?
    let temperature: TemperatureReading?
    let history: [Double]

    var body: some View {
        let percent = load.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
        let average = degrees(temperature?.average)
        let peak = degrees(temperature?.max)
        Tile(title: title, summary: String(localized: "load \(percent), temperature \(average), maximum \(peak)")) {
            Text(percent).font(.system(size: 24, weight: .semibold))
            HStack(spacing: 4) {
                TemperatureLabel(value: temperature?.average)
                Text("max \(peak)", comment: "Highest sensor temperature").foregroundStyle(.secondary)
            }
            Sparkline(values: history)
                .stroke(.cyan, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                .frame(maxHeight: .infinity)
                .background(.white.opacity(0.04))
        }
    }
}

/// Colour is doubled by the icon so it is not the only cue.
private struct TemperatureLabel: View {
    let value: Double?

    var body: some View {
        let (icon, color): (String, Color) = switch value ?? 0 {
        case 90...: ("exclamationmark.triangle.fill", .red)
        case 70...: ("thermometer.high", .orange)
        default: ("thermometer.medium", .primary)
        }
        HStack(spacing: 2) {
            Image(systemName: icon)
            Text(degrees(value))
        }
        .foregroundStyle(color)
    }
}

private struct Sparkline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let step = rect.width / 59
        for (index, value) in values.enumerated() {
            let point = CGPoint(
                x: rect.maxX - CGFloat(values.count - 1 - index) * step,
                y: rect.maxY - 1 - (rect.height - 2) * min(max(value, 0), 1)
            )
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

private struct MemoryTile: View {
    let memory: MemoryReading?
    let helper: HelperClient

    var body: some View {
        let used = memory.map { decimal(Double($0.used) / 1_073_741_824) } ?? "—"
        let total = memory.map { String($0.total / 1_073_741_824) } ?? "—"
        let cached = memory.map { decimal(Double($0.cached) / 1_073_741_824) } ?? "—"
        let swap = memory?.swapUsed.flatMap { $0 > 0 ? decimal(Double($0) / 1_073_741_824) : nil }
        let (pressure, color): (String, Color) = switch memory?.pressure {
        case .normal: (String(localized: "normal", comment: "Memory pressure"), .green)
        case .warning: (String(localized: "elevated", comment: "Memory pressure"), .yellow)
        case .critical: (String(localized: "critical", comment: "Memory pressure"), .red)
        case nil: ("—", .gray)
        }
        let summary = [
            String(localized: "\(used) of \(total) gigabytes used, cache \(cached)"),
            swap.map { String(localized: "swap \($0)") },
            String(localized: "pressure \(pressure)"),
        ].compactMap(\.self).joined(separator: ", ")
        Tile(title: String(localized: "Memory"), summary: summary) {
            UsageValue(used: used, total: total)
            UsageBar(fraction: memory.map { Double($0.used) / Double($0.total) }, color: color)
            Text("cache \(cached) GB").foregroundStyle(.secondary)
            if let swap { Text("swap \(swap) GB").foregroundStyle(.secondary) }
            if memory?.pressure == .warning || memory?.pressure == .critical {
                Label("pressure: \(pressure)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(color)
            }
        } footer: {
            PurgeControl(helper: helper)
        }
    }
}

private struct DiskTile: View {
    let disk: DiskReading?

    var body: some View {
        let total = disk?.total
        let used = total.flatMap { total in disk?.available.map { total - $0 } }
        let usedText = used.map { "\(Int((Double($0) / 1e9).rounded()))" } ?? "—"
        let totalText = total.map { "\(Int((Double($0) / 1e9).rounded()))" } ?? "—"
        let read = decimal(disk?.readBytesPerSecond.map { $0 / 1e6 })
        let write = decimal(disk?.writeBytesPerSecond.map { $0 / 1e6 })
        Tile(
            title: String(localized: "Disk"),
            summary: String(localized: """
                \(usedText) of \(totalText) gigabytes used, reading \(read), writing \(write) megabytes per second
                """)
        ) {
            UsageValue(used: usedText, total: totalText)
            UsageBar(fraction: used.flatMap { used in total.map { Double(used) / Double($0) } }, color: .blue)
            Text(verbatim: "↓ " + String(localized: "\(read) MB/s")).foregroundStyle(.secondary)
            Text(verbatim: "↑ " + String(localized: "\(write) MB/s")).foregroundStyle(.secondary)
        }
    }
}

private struct NetworkTile: View {
    let network: NetworkReading?
    let history: [Double]

    var body: some View {
        let down = speed(network?.receivedBytesPerSecond)
        let up = speed(network?.sentBytesPerSecond)
        // The floor keeps the noise of an idle connection flat.
        let peak = max(history.max() ?? 0, 100_000)
        Tile(title: String(localized: "Network"), summary: String(localized: "download \(down.spoken), upload \(up.spoken)")) {
            Text(verbatim: "↓ \(down.short)").font(.system(size: 20, weight: .semibold)).frame(height: 29)
            Text(verbatim: "↑ \(up.short)").foregroundStyle(.secondary)
            Sparkline(values: history.map { $0 / peak })
                .stroke(.mint, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                .frame(maxHeight: .infinity)
                .background(.white.opacity(0.04))
        }
    }

    private func speed(_ bytes: Double?) -> (short: String, spoken: String) {
        guard let bytes else { return ("—", String(localized: "unknown", comment: "Network speed")) }
        if bytes >= 999_500 {
            let value = decimal(bytes / 1e6)
            return (String(localized: "\(value) MB/s"), String(localized: "\(value) megabytes per second"))
        }
        let value = String(Int((bytes / 1e3).rounded()))
        return (String(localized: "\(value) KB/s"), String(localized: "\(value) kilobytes per second"))
    }
}

private struct UsageValue: View {
    let used: String
    let total: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(used).font(.system(size: 24, weight: .semibold))
            Text("/ \(total) GB").foregroundStyle(.secondary)
        }
        .frame(height: 29)
    }
}

struct UsageBar: View {
    let fraction: Double?
    let color: Color

    var body: some View {
        Capsule()
            .fill(.white.opacity(0.15))
            .overlay {
                GeometryReader { proxy in
                    Capsule().fill(color).frame(width: proxy.size.width * min(max(fraction ?? 0, 0), 1))
                }
            }
            .frame(height: 5)
    }
}

struct FanView: View {
    let fan: FanReading
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fraction = fan.max > 0 ? fan.rpm / fan.max : 0
        let state = fan.isSpinning
            ? String(localized: "spinning", comment: "Fan state") : String(localized: "stopped", comment: "Fan state")
        let rpm = String(localized: "\(String(Int(fan.rpm.rounded()))) rpm")
        HStack(spacing: 8) {
            FanIcon(
                // Coarse steps, so that rpm jitter does not restart the animation.
                turnsPerSecond: fan.isSpinning && !reduceMotion ? 0.3 + (fraction * 4).rounded() / 4 : 0,
                isDimmed: !fan.isSpinning
            )
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(rpm).font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    Text(state).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                UsageBar(fraction: fraction, color: .teal)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fan \(String(fan.id + 1)): \(rpm), \(state)")
    }
}

private func degrees(_ value: Double?) -> String {
    value.map { "\(Int($0.rounded()))°" } ?? "—"
}
