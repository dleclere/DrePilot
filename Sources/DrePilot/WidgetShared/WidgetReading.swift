import Foundation

enum TimerSource: String, Codable {
    case mac, heater
    var name: String { self == .mac ? "Mac" : "Heater" }
}

// The entire data contract between the desktop app and the sandboxed extension.
// No device IDs, credentials, command requests or network access are needed.
struct WidgetReading: Codable, Equatable {
    static let kind = "DrePilot.Heater"
    static let lifetime: TimeInterval = 30 * 60
    static let filename = "heater-widget-v1.json"

    enum Status: String, Codable {
        case on, standby, offline, unavailable, unknown
    }
    struct Point: Codable, Equatable {
        let date: Date
        let room: Double
    }
    let name: String
    let date: Date
    let status: Status
    let room: Double?
    let mode: String?
    let target: Double?
    let fan: Int?
    let timer: Date?
    let history: [Point]
    // Snapshots from older releases have no source. Never guess which it was.
    var timerSource: TimerSource?
    // Absent in older heater snapshots.
    var isFan: Bool? = nil
    var fanSpeed: Int? = nil

    var expires: Date { date.addingTimeInterval(Self.lifetime) }
    func isFresh(at now: Date) -> Bool { date <= now && now < expires }
    func timerEnd(at now: Date) -> Date? {
        guard isFresh(at: now), status == .on, let timer, timer > now else { return nil }
        return timer
    }

    // Include an expiry entry even if the main app quits or the Mac goes offline.
    func timelineDates(from now: Date) -> [Date] {
        guard isFresh(at: now) else { return [now] }
        var dates = [now]
        if let end = timerEnd(at: now), end < expires { dates.append(end) }
        dates.append(expires)
        return dates
    }

    static var sharedFile: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DrePilotWidgetGroup") as? String,
              !group.isEmpty, !group.contains("$("), !group.hasPrefix("."),
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        return root.appendingPathComponent(filename)
    }

    static func read(from url: URL) -> WidgetReading? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func save(_ reading: WidgetReading?, to url: URL) throws {
        if let reading {
            try JSONEncoder().encode(reading).write(to: url, options: [.atomic])
        } else if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

enum WidgetRoute: String {
    case controls = "drepilot://controls"
    case history = "drepilot://history"
    var url: URL { URL(string: rawValue)! }
}
