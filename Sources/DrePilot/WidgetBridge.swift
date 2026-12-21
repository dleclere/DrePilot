import Combine
import Foundation
import ThermalCore
import WidgetKit

extension Controller {
    // Use confirmed device data only. A pending edit can be rolled back by Dreo.
    func widgetReading(at now: Date) -> WidgetReading? {
        guard signedIn, !demo, let device = selected else { return nil }
        guard let r = currentReading(at: now) else {
            let offline = !failedRead && reported?.device.id == device.id && reported?.online == false
            return WidgetReading(name: device.name, date: reported?.time ?? now,
                                 status: offline ? .offline : .unavailable, room: nil, mode: nil,
                                 target: nil, fan: nil, timer: nil, history: [], isFan: device.isFan)
        }
        let home = currentHome(at: now)
        let timer = confirmedTimer(at: now)
        let on = r.on == true
        let start = now.addingTimeInterval(-86400)
        // A 15-minute bucket keeps the chart small while retaining the day's extremes.
        var points: [WidgetReading.Point] = []
        let recent = samples.filter { $0.date >= start && $0.date <= now }
        let buckets = Dictionary(grouping: recent) { Int($0.date.timeIntervalSince1970 / 900) }
        for key in buckets.keys.sorted() {
            guard let bucket = buckets[key], let low = bucket.min(by: { $0.room < $1.room }),
                  let high = bucket.max(by: { $0.room < $1.room }) else { continue }
            for point in (low.date == high.date ? [low] : [low, high].sorted { $0.date < $1.date }) where point.date <= now {
                points.append(.init(date: point.date, room: point.room))
            }
        }
        return WidgetReading(name: device.name, date: r.time,
                             status: on ? .on : r.on == false ? .standby : .unknown,
                             room: r.room, mode: on && r.modeID != nil ? r.modeName : nil,
                             target: !device.isFan && r.canSetTarget ? r.preciseTarget : nil,
                             fan: on && !device.isFan && r.fanOnly && home?.hasFan == true ? home?.fan : nil,
                             timer: on ? timer?.end : nil, history: points, timerSource: on ? timer?.source : nil,
                             isFan: device.isFan, fanSpeed: on ? r.fanSpeed : nil)
    }
}

@MainActor final class WidgetBridge {
    private var changes: AnyCancellable?
    private let file: URL
    private var previous: WidgetReading?
    private var nextReload = Date.distantPast
    private var lastDevice: String?

    init?(model: Controller) {
        guard let file = WidgetReading.sharedFile else { return nil }
        self.file = file
        previous = WidgetReading.read(from: file)
        changes = model.objectWillChange
            .debounce(for: .milliseconds(250), scheduler: DispatchQueue.main)
            .sink { [weak self, weak model] in
                if let model { self?.publish(model) }
            }
    }

    func publish(_ model: Controller) {
        guard !model.restoring else { return }
        let now = Date()
        let reading = model.widgetReading(at: now)
        guard previous != reading || nextReload == .distantPast else { return }
        let changed = previous?.status != reading?.status || lastDevice != model.selected?.id ||
            previous?.name != reading?.name || previous?.mode != reading?.mode ||
            previous?.target != reading?.target || previous?.fan != reading?.fan ||
            previous?.isFan != reading?.isFan || previous?.fanSpeed != reading?.fanSpeed ||
            previous?.timer != reading?.timer || previous?.timerSource != reading?.timerSource ||
            previous?.history.isEmpty != reading?.history.isEmpty
        // Avoid a disk write on every poll and a WidgetKit reload on every sample.
        if !changed, let before = previous, let after = reading, before.room == after.room,
           after.date.timeIntervalSince(before.date) < 60, now < nextReload { return }
        do {
            try WidgetReading.save(reading, to: file)
            previous = reading
            lastDevice = model.selected?.id
            if changed || now >= nextReload {
                nextReload = now.addingTimeInterval(15 * 60)
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetReading.kind)
            }
        } catch {
            NSLog("DrePilot could not update the widget snapshot (%ld)", (error as NSError).code)
        }
    }
}
