import Foundation

enum Edge: String, Codable, CaseIterable {
    case top, right, bottom, left
    var vertical: Bool { self == .left || self == .right }
}

// Original on-disk settings are retained for 0.1 migration.
enum Action: String, Codable, CaseIterable {
    case running, favorites, volume, brightness, disabled
}

struct Zone: Codable {
    var action: Action
    var width: Double
    var speed = 1.0
    var apps: [String] = []
}

struct Settings: Codable {
    var enabled = true
    var haptics = true
    var zones: [Edge: Zone] = [
        .top: Zone(action: .running, width: 0.20),
        .bottom: Zone(action: .favorites, width: 0.20),
        .left: Zone(action: .brightness, width: 0.13),
        .right: Zone(action: .volume, width: 0.13),
    ]
    subscript(edge: Edge) -> Zone {
        get { zones[edge] ?? Zone(action: .disabled, width: 0.13) }
        set { zones[edge] = newValue }
    }
}

struct Point: Equatable, Codable {
    let x, y: Double
    func distance(_ edge: Edge) -> Double {
        switch edge {
        case .top: return 1 - y
        case .bottom: return y
        case .left: return x
        case .right: return 1 - x
        }
    }
}
