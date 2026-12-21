import Foundation
import ThermalCore

/// A validated user choice. The worker validates it again against the most
/// recent device snapshot just before sending it.
struct Adjustment: Identifiable {
    enum Request {
        case standard(Change)
        case home(HomeAction)
    }
    enum Setting: Equatable {
        case power, target, mode, toggle(String), fan, swing, calibration, detection, timer
    }

    let id = UUID()
    let date = Date()
    let request: Request
    let baseline: Reading

    var setting: Setting {
        switch request {
        case .standard(let change):
            switch change.action {
            case .power: return .power
            case .mode: return .mode
            case .fanSpeed: return .fan
            case .swing: return .swing
            case .target, .nativeTarget: return .target
            case .toggle(let field, _): return .toggle(field)
            }
        case .home(let action):
            switch action {
            case .timer: return .timer
            case .offset: return .calibration
            case .fan: return .fan
            case .window: return .detection
            }
        }
    }

    var turnsOff: Bool {
        if case .standard(let change) = request { return change.action == .power(false) }
        return false
    }

    // A timer cancellation must not be combined with a subsequent new timer.
    // Power and child lock also require explicit, ordered decisions.
    var replaceable: Bool {
        switch setting {
        case .power, .toggle("childlock_switch"), .timer: return false
        default: return true
        }
    }
}
