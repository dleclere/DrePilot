import Foundation

public extension Reading {
    /// Returns a local display projection of a previously validated command.
    /// The source snapshot and its observation time are left untouched.
    func projecting(_ action: Action) -> Reading {
        var projected = state
        var displayMode = modeID
        // Reading has already flattened these containers. Parsing them again
        // would overwrite the requested values with the old nested snapshot.
        for key in ["state", "status", "properties", "reported"] { projected.removeValue(forKey: key) }
        switch action {
        case .power(let value):
            guard on != value else { return self }
            projected["power_switch"] = value
        case .target(let c):
            guard limits?.contains(c) == true else { return self }
            let native = fahrenheit ? Int(ceil(Double(c) * 9 / 5 + 32)) : c
            guard number(state["ecolevel"]) != Double(native) else { return self }
            projected["ecolevel"] = native
        case .nativeTarget(let value):
            guard number(state["ecolevel"]) != Double(value) else { return self }
            projected["ecolevel"] = value
        case .mode(let key):
            guard let mode = device.modes.first(where: { $0.id == key }) else { return self }
            if modeID?.lowercased() == key.lowercased() { return self }
            for (field, value) in mode.fields { projected[field] = value }
            // A preset can update only a heat level while the last report still
            // names the previous mode. Keep the selection across further edits.
            displayMode = mode.id
            if !device.isFan {
                projected["hvacmode"] = mode.fields["hvacmode"] ?? (mode.isFan ? "fan_only" : "heat")
            }
        case .fanSpeed(let value):
            guard fanSpeedRange?.contains(value) == true else { return self }
            projected["speed"] = value
        case .swing(let value):
            guard swingOptions.contains(value) else { return self }
            projected["oscmode"] = value
        case .toggle(let key, let value):
            guard flag(state[key]) != value else { return self }
            projected[key] = value
        }
        // Reuse the canonical parser so derived mode, temperature and toggle
        // fields stay consistent with a real readback, retaining snapshot time.
        return (try? Reading(projected, device: device, time: time, displayMode: displayMode)) ?? self
    }
}

public extension HomeState {
    /// Returns a local projection of a Home control while retaining snapshot metadata.
    func projecting(_ action: HomeAction, at date: Date) -> HomeState {
        let fields = action.fields(now: date)
        // Optimistic updates must not recreate a control that disappeared on refresh.
        switch action {
        case .offset where offset == nil, .window where window == nil,
             .timer where timerOff == nil, .fan where !hasFan: return self
        default: break
        }
        var projected = values
        projected.merge(fields) { _, new in new }
        return HomeState(id: id, values: projected, profile: profile, time: time)
    }

    /// Projects the Home side of a pending Open API action. Only values shared
    /// by both interfaces are overlaid; unrelated Home telemetry stays intact.
    func projecting(_ action: Action, reading projectedReading: Reading) -> HomeState {
        var projected = values
        switch action {
        case .power:
            projected["poweron"] = projectedReading.on
        case .toggle(let key, _) where key == "childlock_switch":
            projected["childlockon"] = projectedReading.locked
        case .mode:
            projected["mode"] = projectedReading.fanOnly ? "coolair" : (projectedReading.eco ? "eco" : "hotair")
        case .target, .nativeTarget, .toggle, .fanSpeed, .swing:
            return self
        }
        return HomeState(id: id, values: projected, profile: profile, time: time)
    }
}
