import Foundation
import CryptoKit

public struct Sample: Codable, Identifiable, Equatable {
    public let date: Date
    public let room: Double
    public let target: Double?
    public let external: Double?
    /// True while the heater has power and is in heat or eco mode.
    public let heating: Bool

    public var id: Date { date }

    public init(date: Date, room: Double, target: Double?, external: Double?, heating: Bool) {
        self.date = date
        self.room = room
        self.target = target
        self.external = external
        self.heating = heating
    }
}

public final class History {
    public private(set) var samples: [Sample] = []

    private let fileURL: URL?
    private let demo: Bool
    private var lastAlert: Date?

    private let retention: TimeInterval = 7 * 24 * 60 * 60
    private let alertWindow: TimeInterval = 5 * 60
    private let maxSampleGap: TimeInterval = 2 * 60
    private let alertCooldown: TimeInterval = 20 * 60
    private let minimumWriteInterval: TimeInterval = 60
    private var lastWrite: Date?
    private var needsWrite = false

    /// `directory` is an isolated storage root, useful for tests and alternate app containers.
    /// Demo histories are generated in memory and never read or write files.
    public init(deviceID: String, demo: Bool, directory: URL? = nil, legacyDirectory: URL? = nil) {
        self.demo = demo
        if demo {
            fileURL = nil
            samples = Self.demoSamples()
            return
        }

        let root: URL
        if let directory {
            root = directory
        } else if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            root = support.appendingPathComponent("DrePilot", isDirectory: true)
        } else {
            root = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/DrePilot", isDirectory: true)
        }
        let digest = SHA256.hash(data: Data(deviceID.utf8)).map { String(format: "%02x", $0) }.joined()
        let destination = root.appendingPathComponent(digest + ".json", isDirectory: false)
        // Move only this heater’s history. Leaving a copy would restore it after Clear history.
        if (directory == nil || legacyDirectory != nil) && !FileManager.default.fileExists(atPath: destination.path) {
            let previous = legacyDirectory ?? root.deletingLastPathComponent().appendingPathComponent("Hearth", isDirectory: true)
            let old = previous.appendingPathComponent(destination.lastPathComponent, isDirectory: false)
            if FileManager.default.fileExists(atPath: old.path) {
                try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try? FileManager.default.moveItem(at: old, to: destination)
            }
        }
        fileURL = destination
        load()
        if directory == nil {
            let now = Date()
            let previous = samples.count
            samples.removeAll { $0.date < now.addingTimeInterval(-retention) || $0.date > now.addingTimeInterval(60) }
            if samples.count != previous { needsWrite = true; flush() }
        }
    }

    /// Adds a reading and returns true only when it starts a new rapid-drop alert.
    @discardableResult
    public func record(_ sample: Sample) -> Bool {
        let oldLatest = samples.last?.date
        if let latest = oldLatest, sample.date > latest {
            samples.append(sample)
        } else if let index = samples.firstIndex(where: { $0.date == sample.date }) {
            samples[index] = sample
        } else {
            samples.append(sample)
            samples.sort { $0.date < $1.date }
        }

        if let latest = samples.last?.date {
            samples.removeAll { $0.date < latest.addingTimeInterval(-retention) }
        }

        let isNewReading = oldLatest.map { sample.date > $0 } ?? true
        let alert = isNewReading && detectsRapidDrop(at: sample)
        if alert { lastAlert = sample.date }

        needsWrite = true
        persistIfDue(at: sample.date, force: lastWrite == nil)
        return alert
    }

    public func flush() { persistIfDue(at: Date(), force: true) }

    public func clear() {
        samples.removeAll()
        lastAlert = nil
        lastWrite = nil
        needsWrite = false
        guard let fileURL else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func detectsRapidDrop(at sample: Sample) -> Bool {
        guard sample.heating else { return false }
        if let latestAlert = lastAlert, sample.date.timeIntervalSince(latestAlert) < alertCooldown { return false }
        return detectsDropWithoutCooldown(at: sample)
    }

    private func detectsDropWithoutCooldown(at sample: Sample) -> Bool {
        guard samples.last?.date == sample.date else { return false }
        var newer = sample
        for earlier in samples.dropLast().reversed() {
            let gap = newer.date.timeIntervalSince(earlier.date)
            if gap <= 0 { continue }
            if gap > maxSampleGap || sample.date.timeIntervalSince(earlier.date) > alertWindow { break }
            guard newer.heating, earlier.heating else { break }
            if earlier.room - sample.room >= 2.0 { return true }
            newer = earlier
        }
        return false
    }

    private func load() {
        guard !demo, let fileURL, let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Sample].self, from: data) else { return }
        samples = decoded.sorted { $0.date < $1.date }
        if let latest = samples.last?.date {
            samples.removeAll { $0.date < latest.addingTimeInterval(-retention) }
        }
    }

    private func persistIfDue(at date: Date, force: Bool = false) {
        guard !demo, let fileURL, needsWrite else { return }
        if !force, let lastWrite, date.timeIntervalSince(lastWrite) < minimumWriteInterval { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(samples).write(to: fileURL, options: .atomic)
            lastWrite = date
            needsWrite = false
        } catch {
            // Keep the in-memory history usable if the local disk is unavailable.
        }
    }

    private static func demoSamples() -> [Sample] {
        let now = Date()
        return (0...48).map { index in
            let date = now.addingTimeInterval(TimeInterval(index - 48) * 30 * 60)
            let wave = sin(Double(index) * .pi / 12) * 0.35
            let heating = (index % 8) < 6
            return Sample(date: date, room: 18.4 + wave + Double(index) * 0.025,
                          target: heating ? 20 + (index > 32 ? 1 : 0) : nil, external: 18.2 + Double(index) * 0.026 + sin(Double(index) * .pi / 12) * 0.6,
                          heating: heating)
        }
    }
}
