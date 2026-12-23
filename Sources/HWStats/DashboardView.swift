import HWCore
import ServiceManagement
import SwiftUI

struct DashboardView: View {
    let store: StatsStore
    let notchSize: CGSize

    var body: some View {
        let snapshot = store.snapshot
        VStack(spacing: 8) {
            HeaderStrip(snapshot: snapshot, notchSize: notchSize, helper: store.helper)
            HStack(spacing: 8) {
                LoadTile(title: "Процессор", load: snapshot?.cpuLoad, temperature: snapshot?.cpuTemp, history: store.cpuHistory)
                LoadTile(title: "Видеокарта", load: snapshot?.gpuLoad, temperature: snapshot?.gpuTemp, history: store.gpuHistory)
                MemoryTile(memory: snapshot?.memory, helper: store.helper)
                DiskTile(disk: snapshot?.disk)
            }
            .frame(height: 138)
            FanSection(fans: snapshot?.fans, helper: store.helper)
        }
        .onAppear { store.helper.refresh() }
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
    }
}

private struct HeaderStrip: View {
    let snapshot: HardwareSnapshot?
    let notchSize: CGSize
    let helper: HelperClient

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                Circle().fill(thermal.color).frame(width: 8, height: 8)
                Text(thermal.title)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Тепловое состояние: \(thermal.title)")
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: notchSize.width > 0 ? notchSize.width + 12 : 0, height: 1)

            HStack(spacing: 10) {
                Text("\(decimal(snapshot?.watts)) Вт")
                    .accessibilityLabel("Потребляемая мощность \(decimal(snapshot?.watts)) ватт")
                SettingsMenu(helper: helper)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .medium))
        .frame(height: max(notchSize.height, 32))
    }

    private var thermal: (title: String, color: Color) {
        switch snapshot?.thermalState {
        case .nominal: ("Норма", .green)
        case .fair: ("Тепло", .yellow)
        case .serious: ("Горячо", .orange)
        case .critical: ("Критично", .red)
        default: ("—", .gray)
        }
    }
}

private struct SettingsMenu: View {
    let helper: HelperClient
    @State private var status = SMAppService.mainApp.status

    var body: some View {
        Menu {
            Toggle("Запускать при входе", isOn: Binding(get: { status == .enabled }, set: setLaunchAtLogin))
            if status == .requiresApproval {
                Button("Разрешить в Системных настройках…") { SMAppService.openSystemSettingsLoginItems() }
            }
            if helper.isRegistered {
                Button("Удалить помощник") { Task { await helper.unregister() } }
            }
            Divider()
            Button("Выйти") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "gearshape.fill")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Настройки")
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
            .accessibilityLabel("\(title): \(summary)")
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
        Tile(title: title, summary: "загрузка \(percent), температура \(average), максимум \(peak)") {
            Text(percent).font(.system(size: 24, weight: .semibold))
            HStack(spacing: 4) {
                TemperatureLabel(value: temperature?.average)
                Text("макс \(peak)").foregroundStyle(.secondary)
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
        let total = memory.map { "\($0.total / 1_073_741_824)" } ?? "—"
        let cached = memory.map { decimal(Double($0.cached) / 1_073_741_824) } ?? "—"
        let swap = memory?.swapUsed.flatMap { $0 > 0 ? decimal(Double($0) / 1_073_741_824) : nil }
        let (pressure, color): (String, Color) = switch memory?.pressure {
        case .normal: ("нормальное", .green)
        case .warning: ("повышенное", .yellow)
        case .critical: ("критическое", .red)
        case nil: ("—", .gray)
        }
        Tile(
            title: "Память",
            summary: "занято \(used) из \(total) гигабайт, кэш \(cached), "
                + (swap.map { "своп \($0), " } ?? "") + "давление \(pressure)"
        ) {
            UsageValue(used: used, total: total)
            UsageBar(fraction: memory.map { Double($0.used) / Double($0.total) }, color: color)
            Text("кэш \(cached) ГБ").foregroundStyle(.secondary)
            if let swap { Text("своп \(swap) ГБ").foregroundStyle(.secondary) }
            if memory?.pressure == .warning || memory?.pressure == .critical {
                Label("давление: \(pressure)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(color)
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
            title: "Диск",
            summary: "занято \(usedText) из \(totalText) гигабайт, чтение \(read), запись \(write) мегабайт в секунду"
        ) {
            UsageValue(used: usedText, total: totalText)
            UsageBar(fraction: used.flatMap { used in total.map { Double(used) / Double($0) } }, color: .blue)
            Text("↓ \(read) МБ/с").foregroundStyle(.secondary)
            Text("↑ \(write) МБ/с").foregroundStyle(.secondary)
        }
    }
}

private struct UsageValue: View {
    let used: String
    let total: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(used).font(.system(size: 24, weight: .semibold))
            Text("/ \(total) ГБ").foregroundStyle(.secondary)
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
        let state = fan.isSpinning ? "вращается" : "стоит"
        let rpm = "\(Int(fan.rpm.rounded())) об/мин"
        HStack(spacing: 8) {
            Image(systemName: "fan.fill")
                .font(.system(size: 22))
                .symbolEffect(
                    .rotate.byLayer,
                    // Coarse steps, so that rpm jitter does not restart the effect.
                    options: .repeat(.continuous).speed(0.3 + (fraction * 4).rounded() / 4),
                    isActive: fan.isSpinning && !reduceMotion
                )
                .foregroundStyle(fan.isSpinning ? .primary : .secondary)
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
        .accessibilityLabel("Вентилятор \(fan.id + 1): \(rpm), \(state)")
    }
}

private func decimal(_ value: Double?) -> String {
    value?.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "ru_RU"))) ?? "—"
}

private func degrees(_ value: Double?) -> String {
    value.map { "\(Int($0.rounded()))°" } ?? "—"
}
