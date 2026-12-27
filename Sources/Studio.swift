import Foundation

struct Field: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var x = 0.1, y = 0.1, w = 0.35, h = 0.22
    var outline: [Point]?
    var oval = false
    var region = Region()
    func contains(_ point: Point) -> Bool {
        let u = (point.x - x) / w
        let v = (1 - point.y - y) / h
        if let outline, var last = outline.last {
            var inside = false
            for point in outline {
                if (point.y > v) != (last.y > v)
                    && u < (last.x - point.x) * (v - point.y) / (last.y - point.y) + point.x
                {
                    inside.toggle()
                }
                last = point
            }
            return inside
        }
        return oval ? hypot(u - 0.5, v - 0.5) <= 0.5 : (0...1).contains(u) && (0...1).contains(v)
    }
    var valid: Bool {
        (outline.map {
            (4...1024).contains($0.count) && $0.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }
        } ?? true) && w >= 0.05 && h >= 0.05 && x >= 0 && y >= 0 && x + w <= 1.00001 && y + h <= 1.00001
    }
}
extension Profile {
    var fields: [Field] {
        get { layout ?? [] }
        set { layout = newValue }
    }
    func field(at p: Point) -> Field? { fields.last { $0.region.active && $0.contains(p) } }
    func overlay(_ field: Field) -> Profile {
        var copy = self
        copy.id = field.id
        copy.name = field.name
        copy.zones = [:]
        copy[.center] = field.region
        return copy
    }
}
extension Region {
    var acceleration: Double {
        get { gain ?? 0 }
        set { gain = newValue }
    }
    var smoothing: Double {
        get { damping ?? 0 }
        set { damping = newValue }
    }
    var perpendicular: Command {
        get { second ?? .off }
        set { second = newValue }
    }
}
struct Dynamics {
    var time: Double?
    var previous = 0.0
    var velocity = 0.0
    mutating func process(_ d: Double, at now: Double, zone: Region) -> Double {
        let dt = min(0.1, max(0.004, now - (time ?? now - 0.035)))
        time = now
        velocity += (min(4, abs(d) / dt) - velocity) * min(1, dt * 22)
        let factor = 1 + zone.acceleration * (min(2.4, 0.35 + velocity * 1.1) - 1)
        if previous * d < 0 { previous = 0 }
        previous = previous * zone.smoothing + d * factor * (1 - zone.smoothing)
        return previous
    }
}
struct Calibration {
    var traces = [[Point]]()
    var result: (Protection, Double, Double)? {
        let strokes = traces.filter { ($0.map(\.x).max() ?? 0) - ($0.map(\.x).min() ?? 0) > 0.20 }
        guard strokes.count >= 3 else { return nil }
        let paths = strokes.suffix(3)
        var span = 0.0
        var wobble = 0.0
        var depth = 0.0
        for path in paths {
            let xs = path.map(\.x)
            let ys = path.map(\.y)
            span += (xs.max()! - xs.min()!) / 3
            wobble += (ys.max()! - ys.min()!) / 3
            depth += ys.max()! / 3
        }
        let guardrails = Protection(
            minimum: min(0.08, max(0.014, wobble * 0.7)),
            angle: min(65, 25 + atan2(wobble, span) * 180 / Double.pi))
        return (guardrails, min(2, max(0.4, 0.58 / span)), min(0.30, max(0.09, depth + 0.035)))
    }
}

// Portable profiles are declarative. They cannot import executable code or URLs.
struct Recipe: Codable {
    let name: String
    let bundle: String
    let edges: [String]
    var double: String?
    static func command(_ id: String) -> Command? {
        Command.allCases.first {
            String(describing: $0) == id && ![.sequence, .shortcut, .radial, .panel, .open].contains($0)
        }
    }
    func make() -> Profile? {
        let commands = edges.compactMap(Self.command)
        guard edges.count == 4, commands.count == 4, !name.isEmpty, name.count <= 64, bundle.count <= 200 else {
            return nil
        }
        var result = Profile()
        result.name = name
        result.bundle = bundle
        for (area, cmd) in zip([Place.top, .right, .bottom, .left], commands) {
            result[area][.slide] = Rule(command: cmd)
        }
        if let double {
            guard let cmd = Self.command(double) else { return nil }
            result[.bottom][.double_Tap] = Rule(command: cmd)
        }
        return result
    }
}
