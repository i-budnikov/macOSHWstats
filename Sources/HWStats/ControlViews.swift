import HWCore
import SwiftUI

struct PurgeControl: View {
    let helper: HelperClient

    var body: some View {
        Group {
            if helper.isPurging {
                ProgressView().controlSize(.small).accessibilityLabel("Очистка кэша")
            } else if let result = helper.purgeResult {
                Text(result).foregroundStyle(.secondary).help(result)
            } else {
                Button("Очистить кэш") { Task { await helper.purge() } }
                    .controlSize(.small)
                    .help("Сбрасывает файловый кэш. Память программ не затрагивается.")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 20)
    }
}

struct FanSection: View {
    let fans: [FanReading]?
    let helper: HelperClient

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Вентиляторы").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if fans?.isEmpty == false { FanControls(helper: helper) }
            }
            .frame(height: 22)
            if let fans, !fans.isEmpty {
                HStack(spacing: 16) {
                    ForEach(fans) { FanView(fan: $0) }
                }
            } else {
                Text(fans == nil ? "—" : "В этом Mac нет вентиляторов").font(.system(size: 12))
            }
            if let message = helper.message {
                Label(message, systemImage: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .help(message)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
    }
}

private struct FanControls: View {
    private enum Choice: CaseIterable {
        case auto, off, manual, max

        var title: String {
            switch self {
            case .auto: "Авто"
            case .off: "Выкл"
            case .manual: "Вручную"
            case .max: "Макс"
            }
        }
    }

    let helper: HelperClient
    @State private var fraction = 0.5

    var body: some View {
        switch helper.status {
        case .enabled:
            // Not while the request is pending: a refused one would flash the slider.
            if case .manual = helper.mode, case .manual = helper.confirmedMode {
                Slider(value: $fraction, in: 0...1) { editing in
                    if !editing { send(.manual(fraction)) }
                }
                .controlSize(.small)
                .frame(width: 130)
                .accessibilityLabel("Скорость вентиляторов")
                .onAppear { fraction = helper.manualFraction }
            }
            Picker("Режим вентиляторов", selection: Binding(get: { choice }, set: select)) {
                ForEach(Choice.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .labelsHidden()
            .fixedSize()
        case .requiresApproval:
            Button("Разрешить в Системных настройках") { helper.enable() }.controlSize(.small)
        default:
            Button("Включить управление") { helper.enable() }.controlSize(.small)
        }
    }

    private var choice: Choice {
        switch helper.mode {
        case .auto: .auto
        case .off: .off
        case .manual: .manual
        case .max: .max
        }
    }

    private func select(_ choice: Choice) {
        switch choice {
        case .auto: send(.auto)
        case .off: send(.off)
        case .manual: send(.manual(helper.manualFraction))
        case .max: send(.max)
        }
    }

    private func send(_ mode: FanMode) {
        Task { await helper.setFanMode(mode) }
    }
}
