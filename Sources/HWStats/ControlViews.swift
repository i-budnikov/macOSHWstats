import HWCore
import SwiftUI

struct PurgeControl: View {
    let helper: HelperClient

    var body: some View {
        Group {
            if helper.isPurging {
                ProgressView().controlSize(.small).accessibilityLabel("Clearing cache")
            } else if let result = helper.purgeResult {
                Text(result)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .help(result)
            } else {
                Button("Clear Cache") { Task { await helper.purge() } }
                    .controlSize(.small)
                    .help("Clears the file cache. App memory isn’t affected.")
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
                Text("Fans").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if fans?.isEmpty == false { FanControls(helper: helper) }
            }
            .frame(height: 22)
            if let fans, !fans.isEmpty {
                HStack(spacing: 16) {
                    ForEach(fans) { FanView(fan: $0) }
                }
            } else {
                Text(fans == nil ? "—" : String(localized: "This Mac has no fans")).font(.system(size: 12))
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
            case .auto: String(localized: "Auto", comment: "Fan mode: macOS controls the fans")
            case .off: String(localized: "Off", comment: "Fan mode: fans stopped")
            case .manual: String(localized: "Manual", comment: "Fan mode: speed set with a slider")
            case .max: String(localized: "Max", comment: "Fan mode: full speed")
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
                .accessibilityLabel("Fan speed")
                .onAppear { fraction = helper.manualFraction }
            }
            Picker("Fan mode", selection: Binding(get: { choice }, set: select)) {
                ForEach(Choice.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .labelsHidden()
            .fixedSize()
        case .requiresApproval:
            Button("Allow in System Settings") { helper.enable() }.controlSize(.small)
        default:
            Button("Turn On Control") { helper.enable() }.controlSize(.small)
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
