import SwiftUI
import Charts
import ThermalCore

private enum Trace: String, CaseIterable {
    case room = "Room", target = "Eco target", external = "Thermometer"
    var colour: Color {
        switch self {
        case .room: return .copper
        case .target: return .blue
        case .external: return .teal
        }
    }
    var stroke: StrokeStyle {
        switch self {
        case .room: return StrokeStyle(lineWidth: 2.5, lineCap: .round)
        case .target: return StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [6, 4])
        case .external: return StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [1, 4])
        }
    }
    func value(_ s: Sample) -> Double? {
        switch self {
        case .room: return s.room
        case .target: return s.target
        case .external: return s.external
        }
    }
}

private struct TraceSwatch: View {
    let trace: Trace
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 1, y: 4))
            path.addLine(to: CGPoint(x: 25, y: 4))
        }
        .stroke(trace.colour, style: trace.stroke)
        .frame(width: 26, height: 8)
        .accessibilityHidden(true)
    }
}

private struct Vertex: Identifiable {
    let trace: Trace
    let segment: Int
    let date: Date
    let value: Double
    let isolated: Bool
    var key: String { trace.rawValue + String(segment) }
    var id: String { key + String(date.timeIntervalSince1970) }
}

// Split missing segments before reducing dense data. Keep highs and lows inside each pixel bucket.
private func vertices(_ samples: [Sample], demo: Bool) -> [Vertex] {
    var output: [Vertex] = []
    for trace in Trace.allCases {
        var segment = 0
        var points: [(Date, Double)] = []
        func finish() {
            guard !points.isEmpty else { return }
            let stride = max(1, points.count / 280)
            for start in Swift.stride(from: 0, to: points.count, by: stride) {
                let bucket = points[start..<min(start + stride, points.count)]
                var indexes = Set<Int>()
                if let lo = bucket.indices.min(by: { points[$0].1 < points[$1].1 }),
                   let hi = bucket.indices.max(by: { points[$0].1 < points[$1].1 }) {
                    indexes.insert(lo)
                    indexes.insert(hi)
                }
                if bucket.endIndex == points.count { indexes.insert(points.count - 1) }
                for i in indexes.sorted() {
                    output.append(Vertex(trace: trace, segment: segment, date: points[i].0, value: points[i].1,
                                         isolated: points.count == 1))
                }
            }
            points.removeAll(keepingCapacity: true)
            segment += 1
        }
        for sample in samples {
            guard let value = trace.value(sample) else { finish(); continue }
            if let previous = points.last, sample.date.timeIntervalSince(previous.0) > (demo ? 1900 : 130) { finish() }
            points.append((sample.date, value))
        }
        finish()
    }
    return output
}

struct TemperatureHistory: View {
    @ObservedObject var model: Controller
    @Environment(\.drePilotLayout) private var layout
    @State private var hours = 24
    @State private var selection: Date?
    @State private var hoverDate: Date?
    @State private var clearing = false
    @FocusState private var chartFocused: Bool
    var body: some View {
        let end = Date()
        let start = end.addingTimeInterval(-3600 * Double(hours))
        let data = model.samples.filter { $0.date >= start && $0.date <= end }
        let points = vertices(data, demo: model.demo)
        let focus = (hoverDate ?? selection).flatMap { date in
            data.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        } ?? data.last
        let narrow = layout.contentWidth < 550
        let compactLegend = layout.contentWidth < 740
        let present = Trace.allCases.filter { trace in
            trace != .external || points.contains(where: { $0.trace == trace })
        }
        let graph = VStack(alignment: .leading, spacing: layout.short ? 9 : 14) {
            HStack(spacing: 8) {
                Text(narrow ? "History" : "Temperature history")
                    .font(.title2.weight(.semibold))
                Spacer(minLength: 0)
                Picker("Time range", selection: $hours) {
                    Text("1 hour").tag(1)
                    Text("24 hours").tag(24)
                    Text("7 days").tag(168)
                }.labelsHidden().pickerStyle(.segmented)
                .frame(maxWidth: narrow ? 223 : 260).onChange(of: hours) { _, _ in
                    selection = nil
                    hoverDate = nil
                }
            }
            VStack(alignment: .leading, spacing: compactLegend ? 9 : 18) {
                if compactLegend, let focus {
                    Text(focus.date.formatted(date: .abbreviated, time: .shortened))
                        .foregroundStyle(Color.dim).font(.caption)
                }
                HStack(spacing: compactLegend ? 5 : 18) {
                    ForEach(present, id: \.self) { trace in
                        let label = compactLegend && trace == .external ? "Sensor" : trace.rawValue
                        let pair = compactLegend ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 6))
                        pair {
                            HStack(spacing: 5) {
                                TraceSwatch(trace: trace)
                                Text(label).foregroundStyle(Color.dim).font(.caption)
                            }
                            Text(focus.flatMap(trace.value).map(degrees) ?? "—").fontWeight(.semibold).monospacedDigit()
                        }.fixedSize(horizontal: true, vertical: false)
                            .frame(maxWidth: compactLegend ? .infinity : nil, alignment: .leading)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(trace.rawValue)
                            .accessibilityValue(focus.flatMap(trace.value).map(degrees) ?? "No reading")
                    }
                    if !compactLegend, let focus {
                        Spacer(minLength: 0)
                        Text(focus.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Color.dim)
                    }
                }.accessibilityElement(children: .contain)
                if points.isEmpty {
                    ContentUnavailableView("Waiting for readings", systemImage: "chart.xyaxis.line",
                        description: Text("DrePilot adds a sample when the device reports a room temperature."))
                } else {
                    plot(points, start: start, end: end, selected: focus?.date)
                        .focusable()
                        .focused($chartFocused)
                        .onMoveCommand { direction in
                            guard direction == .left || direction == .right, !data.isEmpty else { return }
                            let current = focus.flatMap { sample in data.firstIndex(where: { $0.date == sample.date }) } ?? data.count - 1
                            let next = min(max(current + (direction == .left ? -1 : 1), 0), data.count - 1)
                            selection = data[next].date
                            hoverDate = nil
                        }
                        .overlay {
                            if chartFocused {
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(Color.accentColor, lineWidth: 2)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                }
            }.padding(compactLegend ? 14 : 21).frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentPanel()
            HStack {
                Note(narrow ? "Point, drag or use arrow keys to inspect." : "Point or drag across the graph, or focus it and use the arrow keys. DrePilot keeps seven days on this Mac while running.")
                Spacer()
                Button("Clear history…") { clearing = true }.disabled(model.samples.isEmpty).fixedSize()
            }
        }
        return GeometryReader { proxy in
            ScrollView {
                graph.padding(1).frame(height: max(proxy.size.height, 260))
            }.scrollBounceBehavior(.basedOnSize)
        }.alert("Clear this device’s history?", isPresented: $clearing) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) { model.clearHistory() }
        } message: { Text("This removes the saved readings for this device on this Mac. New readings will continue to appear.") }
    }

    private func labelAnchor(_ date: Date, start: Date, end: Date) -> UnitPoint {
        let fraction = date.timeIntervalSince(start) / end.timeIntervalSince(start)
        let margin = 32 / max(1, layout.contentWidth - 100)
        if fraction < margin { return .topLeading }
        if fraction > 1 - margin { return .topTrailing }
        return .top
    }

    private func plot(_ points: [Vertex], start: Date, end: Date, selected: Date?) -> some View {
        let bottom = floor(points.map(\.value).min() ?? 0) - 0.5
        let top = ceil(points.map(\.value).max() ?? 25) + 0.5
        return Chart {
            ForEach(points) { p in
                if p.isolated {
                    PointMark(x: .value("Time", p.date), y: .value(p.trace.rawValue, p.value))
                        .foregroundStyle(p.trace.colour)
                } else {
                    LineMark(x: .value("Time", p.date), y: .value(p.trace.rawValue, p.value),
                             series: .value("Series", p.key))
                        .foregroundStyle(p.trace.colour)
                        .lineStyle(p.trace.stroke)
                        .interpolationMethod(p.trace == .target ? .stepEnd : .linear)
                }
            }
            if let selected, hoverDate != nil || selection != nil {
                RuleMark(x: .value("Reading", selected)).foregroundStyle(Color.dim.opacity(0.6))
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: bottom...top)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: layout.short ? 3 : 5)) { axis in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.22))
                AxisValueLabel { if let n = axis.as(Double.self) { Text(degrees(n)) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: max(3, min(11, Int(layout.contentWidth / 110))))) { axis in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.14))
                if let date = axis.as(Date.self) {
                    AxisValueLabel(anchor: labelAnchor(date, start: start, end: end),
                                   collisionResolution: .greedy(minimumSpacing: 8)) {
                        if hours == 168 {
                            Text(date.formatted(.dateTime.weekday(.abbreviated).day()))
                        } else if hours == 24 && layout.tight && Calendar.current.component(.minute, from: date) == 0 {
                            Text(date.formatted(.dateTime.hour()))
                        } else {
                            Text(date.formatted(date: .omitted, time: .shortened))
                        }
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let frame = geometry[anchor]
                    Rectangle().fill(.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                guard frame.contains(location) else { hoverDate = nil; return }
                                hoverDate = proxy.value(atX: location.x - frame.minX, as: Date.self)
                            case .ended:
                                hoverDate = nil
                            }
                        }
                        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                            chartFocused = true
                            let x = min(max(value.location.x - frame.minX, 0), frame.width)
                            selection = proxy.value(atX: x, as: Date.self)
                        })
                }
            }
        }
        .accessibilityLabel("Temperature history chart")
        .accessibilityHint("Shows room, target and thermometer readings over the selected time range.")
    }
}
