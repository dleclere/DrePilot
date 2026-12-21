import SwiftUI
import ThermalCore

struct NativeFanSpeedRow: View {
    @ObservedObject var model: Controller
    let reading: Reading
    var diameter: CGFloat = 30

    var body: some View {
        HStack(spacing: 6) {
            Text("Fan speed").fontWeight(.medium)
            Spacer()
            if let speed = reading.fanSpeed {
                if reading.fanSpeedRange != nil {
                    FanSpeedStep(model: model, deviceID: reading.device.id, delta: -1, diameter: diameter)
                }
                Text(speed.formatted()).fontWeight(.medium).monospacedDigit()
                    .frame(minWidth: 27)
                    .accessibilityLabel("Fan speed \(speed)")
                if reading.fanSpeedRange != nil {
                    FanSpeedStep(model: model, deviceID: reading.device.id, delta: 1, diameter: diameter)
                }
            } else {
                Text("Unavailable").foregroundStyle(.secondary)
            }
        }
    }
}

struct FanSpeedStep: View {
    @ObservedObject var model: Controller
    let deviceID: String
    let delta: Int
    var diameter: CGFloat = 44

    var body: some View {
        let label = delta < 0 ? "Decrease fan speed" : "Increase fan speed"
        Button {
            if let action { model.request(action, for: deviceID) }
        } label: {
            Image(systemName: delta < 0 ? "minus" : "plus")
                .font(.system(size: diameter < 44 ? 13 : 18, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: diameter, height: diameter)
                .background(Color.primary.opacity(0.075), in: Circle())
                .contentShape(Circle())
        }.buttonStyle(.plain)
            .controlSize(diameter < 44 ? .regular : .large)
            .frame(width: diameter, height: diameter)
            .disabled(action.map(model.available) != true)
            .accessibilityLabel(label).help(label)
    }

    private var action: Action? {
        // Read the projected speed at click time, including a preceding click
        // SwiftUI may not have rendered yet.
        guard let reading = model.reading, reading.device.id == deviceID,
              reading.canSetFanSpeed, let speed = reading.fanSpeed else { return nil }
        let (next, overflow) = speed.addingReportingOverflow(delta)
        guard !overflow, reading.fanSpeedRange?.contains(next) == true else { return nil }
        return .fanSpeed(next)
    }
}

struct SwingModePicker: View {
    @ObservedObject var model: Controller
    let reading: Reading

    var body: some View {
        HStack(spacing: 8) {
            Label("Oscillation mode", systemImage: "arrow.left.and.right")
                .lineLimit(1)
            Spacer(minLength: 0)
            Menu {
                ForEach(reading.swingOptions, id: \.self) { mode in
                    Button {
                        model.request(.swing(mode), for: reading.device.id)
                    } label: {
                        if mode == reading.swingMode { Label(mode.capitalized, systemImage: "checkmark") }
                        else { Text(mode.capitalized) }
                    }.disabled(!model.available(.swing(mode)))
                }
            } label: {
                Text(reading.swingMode?.capitalized ?? "Choose mode").lineLimit(1)
            }.menuStyle(.borderlessButton)
                .disabled(!reading.swingOptions.contains { model.available(.swing($0)) })
                .accessibilityLabel("Oscillation mode")
                .accessibilityValue(reading.swingMode?.capitalized ?? "Unavailable")
        }
    }
}

/// A readout of the native speed range, with the first level visible at minimum.
struct FanGauge: View {
    let level: Int
    let range: ClosedRange<Int>
    let active: Bool

    var body: some View {
        let fraction = CGFloat(level - range.lowerBound + 1) / CGFloat(range.count)
        let line = StrokeStyle(lineWidth: 9, lineCap: .round)
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), style: line)
            Circle().trim(from: 0, to: fraction)
                .stroke(active ? Color.blue : Color.secondary, style: line)
                .rotationEffect(.degrees(-90))
        }.accessibilityHidden(true)
    }
}
