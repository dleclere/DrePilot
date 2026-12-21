import SwiftUI
import WidgetKit

struct HeaterEntry: TimelineEntry {
    let date: Date
    let reading: WidgetReading?
}

struct HeaterProvider: TimelineProvider {
    func placeholder(in context: Context) -> HeaterEntry { .example }

    func getSnapshot(in context: Context, completion: @escaping (HeaterEntry) -> Void) {
        completion(context.isPreview ? .example : HeaterEntry(date: Date(), reading: load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HeaterEntry>) -> Void) {
        let now = Date()
        let reading = load()
        let entries = (reading?.timelineDates(from: now) ?? [now]).map { HeaterEntry(date: $0, reading: reading) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60))))
    }

    private func load() -> WidgetReading? {
        WidgetReading.sharedFile.flatMap(WidgetReading.read(from:))
    }
}

extension HeaterEntry {
    // Gallery content is isolated from the timeline and the shared container.
    static var example: HeaterEntry {
        let now = Date()
        let points = (0...96).map { i -> WidgetReading.Point in
            let t = Double(i) / 96
            let room = 19.4 + 0.65 * sin(t * .pi * 2) - 0.35 * sin(t * .pi * 6)
            return .init(date: now.addingTimeInterval((t - 1) * 86400), room: room)
        }
        return HeaterEntry(date: now, reading: WidgetReading(name: "Living room", date: now,
            status: .on, room: 19.4, mode: "Eco", target: 21, fan: nil,
            timer: now.addingTimeInterval(3600), history: points))
    }
}

@main
struct DrePilotWidgets: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetReading.kind, provider: HeaterProvider()) { entry in
            HeaterWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackdrop() }
                .widgetURL(WidgetRoute.controls.url)
        }
        .configurationDisplayName("Dreo Device")
        .description("See the last device reading, mode and timer. Choose Large for heater temperature history.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
