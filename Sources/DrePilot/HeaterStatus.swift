import Foundation
import ThermalCore

extension Controller {
    // Keep the same freshness boundary as Reading.change and HomeState.permits.
    // Projected choices can move controls immediately, but aren't measurements.
    func currentReading(at now: Date) -> Reading? {
        guard signedIn, !failedRead, let reported, reported.online, selected?.id == reported.device.id,
              (0...45).contains(now.timeIntervalSince(reported.time)) else { return nil }
        return reported
    }

    func currentHome(at now: Date) -> HomeState? {
        guard linked, let h = reportedHome, h.online, let current = currentReading(at: now), h.matches(current.device),
              (0...45).contains(now.timeIntervalSince(h.time)) else { return nil }
        return h
    }

    func powerStatus(at now: Date) -> String {
        guard let reading else { return "Unavailable" }
        if !reading.online { return "Offline" }
        if currentReading(at: now) == nil { return "Out of date" }
        if changingPower { return reading.on == true ? "Turning on…" : "Turning off…" }
        guard let on = reading.on else { return "Unknown" }
        if on && menuHeating(at: now) { return "Heating" }
        return on ? "On" : "Standby"
    }

    func confirmedTimer(at now: Date) -> (source: TimerSource, end: Date)? {
        if let end = localEnd, end > now { return (.mac, end) }
        guard let home = currentHome(at: now), home.power == true, reported?.on == true,
              let end = home.offDate, end > now else { return nil }
        return (.heater, end)
    }

    func timerSummary(at now: Date) -> String? {
        if changingTimer {
            return (home?.timerOff ?? 0) > 0 ? "Setting heater timer…" : "Cancelling heater timer…"
        }
        guard let timer = confirmedTimer(at: now) else { return nil }
        return timer.source.name + " timer · " + timer.end.formatted(date: .omitted, time: .shortened)
    }

    var canSwitchHeaters: Bool { !busy && !syncing && !renewing && !pendingTimer }

    func heaterName(_ heater: Heater) -> String {
        let duplicate = devices.contains { $0.id != heater.id && $0.name == heater.name }
        return duplicate ? "\(heater.name) · …\(heater.id.suffix(4))" : heater.name
    }
}

extension Mode {
    var spokenName: String {
        guard name.count == 2, name.first == "H", let level = name.last?.wholeNumberValue else { return name }
        return "Heat level \(level)"
    }

    var fanSymbol: String {
        let identifier = id.lowercased()
        if identifier.contains("sleep") { return "moon.stars" }
        if identifier.contains("natural") { return "wind" }
        if identifier.contains("auto") { return "sparkles" }
        if identifier.contains("turbo") { return "speedometer" }
        return "fan"
    }
}
