import SwiftUI
import WidgetKit

struct WidgetBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        LinearGradient(colors: dark
            ? [Color(red: 0.21, green: 0.16, blue: 0.13), Color(white: 0.105)]
            : [Color(red: 1, green: 0.94, blue: 0.88), Color(red: 1, green: 0.99, blue: 0.98)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct HeaterWidgetView: View {
    let entry: HeaterEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.colorScheme) private var scheme

    private var compact: Bool { family == .systemSmall }
    private var large: Bool { family == .systemLarge }
    private var isFan: Bool { entry.reading?.isFan == true }
    private var accent: Color {
        guard rendering == .fullColor else { return .primary }
        if isFan { return scheme == .dark ? .cyan : .blue }
        return scheme == .dark ? Color(red: 1, green: 0.65, blue: 0.38) : Color(red: 0.69, green: 0.25, blue: 0.07)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 12 : 5) {
            HStack(spacing: 5) {
                Image(systemName: isFan ? "fan.fill" : "heater.vertical.fill").foregroundStyle(accent)
                    .widgetAccentable().accessibilityHidden(true)
                Text(entry.reading?.name ?? "DrePilot").font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                if !compact, let r = entry.reading, let end = r.timerEnd(at: entry.date) {
                    let origin = r.timerSource.map { $0.name + " " } ?? ""
                    let time = end.formatted(date: .omitted, time: .shortened)
                    Label(origin + time, systemImage: "moon.stars")
                        .font(.caption.weight(.medium)).fixedSize()
                        .accessibilityLabel(origin + "off timer at " + time)
                }
            }
            if let reading = entry.reading {
                if !reading.isFresh(at: entry.date) {
                    message("Reading expired", detail: "Open DrePilot to refresh.", icon: "clock.arrow.circlepath")
                } else if reading.status == .offline || reading.status == .unavailable {
                    message(reading.status == .offline ? "Device offline" : "No reading",
                            detail: "Open DrePilot to check.", icon: "wifi.slash")
                } else {
                    values(reading)
                    if large && (!isFan || !reading.history.isEmpty) {
                        Divider()
                        Link(destination: WidgetRoute.history.url) {
                            history(reading)
                        }.buttonStyle(.plain)
                    }
                }
            } else {
                message("Open DrePilot", detail: "Connect a device to see readings.", icon: "heater.vertical")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .privacySensitive()
    }

    private func message(_ title: String, detail: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if !compact { Image(systemName: icon).font(.title2).foregroundStyle(accent) }
            Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder private func values(_ r: WidgetReading) -> some View {
        let mode = r.status == .standby ? "Standby" : r.mode ?? (r.status == .on ? "On" : "Power unknown")
        if isFan {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.status == .on ? "Fan speed" : "Power").font(.caption).foregroundStyle(.secondary)
                Text(r.status == .on ? r.fanSpeed.map(String.init) ?? "—" : mode)
                    .font(.system(size: compact ? 32 : 38, weight: .medium, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                if r.status == .on {
                    Text([mode, r.room.map(temperature)].compactMap { $0 }.joined(separator: " · "))
                        .font(.callout.weight(.semibold)).foregroundStyle(accent).widgetAccentable()
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Label("Read " + r.date.formatted(date: .omitted, time: .shortened), systemImage: "clock")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
        } else {
            heaterValues(r, mode: mode)
        }
    }

    @ViewBuilder private func heaterValues(_ r: WidgetReading, mode: String) -> some View {
        let detail = r.target.map(temperature) ?? r.fanSpeed.map { "Speed " + String($0) } ?? r.fan.map { "F" + String($0) }
        Spacer(minLength: 0)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Room").font(.caption).foregroundStyle(.secondary)
                Text(r.room.map(temperature) ?? "—")
                    .font(.system(size: compact ? 32 : 38, weight: .medium, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            }.accessibilityElement(children: .combine)
            if !compact {
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(r.target != nil ? "Eco target" : (r.fan != nil || r.fanSpeed != nil) ? "Fan speed" : "Mode")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(detail ?? mode).font(.title2.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(accent).widgetAccentable()
                }.accessibilityElement(children: .combine)
            }
        }
        if compact {
            Text([mode, detail].compactMap { $0 }.joined(separator: " · "))
                .font(.callout.weight(.semibold)).foregroundStyle(accent).widgetAccentable()
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        Spacer(minLength: 0)
        Label("Read " + r.date.formatted(date: .omitted, time: .shortened), systemImage: "clock")
            .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
    }

    private func temperature(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1))) + "°C"
    }

    private func history(_ r: WidgetReading) -> some View {
        let series = r.history
        let low = series.map(\.room).min()
        let high = series.map(\.room).max()
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Last 24 hours").font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            if let low, let high, series.count > 1 {
                TemperatureTrace(points: series, end: r.date, low: low, high: high)
                    .foregroundStyle(accent).widgetAccentable().frame(height: 75)
                    .accessibilityHidden(true)
                HStack {
                    Text("Low " + temperature(low))
                    Spacer()
                    Text("High " + temperature(high))
                }.font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Room history will appear as readings arrive.").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
            }
        }.accessibilityElement(children: .combine).accessibilityHint("Opens temperature history")
    }
}

// Leave breaks for long gaps, so time asleep doesn't appear as measured heat.
private struct TemperatureTrace: View {
    let points: [WidgetReading.Point]
    let end: Date
    let low: Double
    let high: Double

    var body: some View {
        Canvas { context, size in
            let height = size.height - 10
            let span = max(1, high - low)
            var path = Path()
            var last: Date?
            for item in points {
                let x = (1 + item.date.timeIntervalSince(end) / 86400) * (size.width - 6) + 3
                let y = size.height / 2 - (item.room - (high + low) / 2) / span * height
                let point = CGPoint(x: x, y: y)
                if let last, item.date.timeIntervalSince(last) <= 1800 {
                    path.addLine(to: point)
                } else {
                    path.move(to: point)
                    context.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)), with: .foreground)
                }
                last = item.date
            }
            context.stroke(path, with: .foreground, style: .init(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            if let p = path.currentPoint {
                context.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .foreground)
            }
        }
    }
}
