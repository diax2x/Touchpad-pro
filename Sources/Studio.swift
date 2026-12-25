import Foundation

struct Field: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var x = 0.1, y = 0.1, w = 0.35, h = 0.22
    var outline: [Point]?
    var oval = false
    mutating func fit(_ path: [Point]) {
        guard path.count > 3 else { return }
        let xs = path.map(\.x)
        let ys = path.map { 1 - $0.y }
        x = xs.min()!
        y = ys.min()!
        w = xs.max()! - x
        h = ys.max()! - y
        guard w >= 0.05, h >= 0.05 else { return }
        outline = path.map { Point(x: ($0.x - x) / w, y: (1 - $0.y - y) / h) }
    }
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
    var symbols: [Drawing] {
        get { drawings ?? [] }
        set { drawings = newValue }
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
struct Drawing: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var samples = [Point]()
    var rule = Rule()
    // Equidistant samples keep the template independent of event rate.
    static func normalize(_ path: [Point]) -> [Point] {
        guard path.count >= 4 else { return [] }
        var distances = [0.0]
        for (a, b) in zip(path, path.dropFirst()) {
            distances.append(distances.last! + hypot(a.x - b.x, a.y - b.y))
        }
        let length = distances.last!
        guard length >= 0.12 else { return [] }
        let xs = path.map(\.x)
        let ys = path.map(\.y)
        let x = xs.min()!
        let y = ys.min()!
        let scale = max(xs.max()! - x, ys.max()! - y)
        guard scale >= 0.07 else { return [] }
        var result = [Point]()
        var i = 1
        for n in 0..<32 {
            let at = length * Double(n) / 31
            while i < path.count - 1 && distances[i] < at { i += 1 }
            let a = path[i - 1]
            let b = path[i]
            let t = (at - distances[i - 1]) / max(1e-10, distances[i] - distances[i - 1])
            result.append(Point(x: (a.x + (b.x - a.x) * t - x) / scale, y: (a.y + (b.y - a.y) * t - y) / scale))
        }
        return result
    }
    static func match(_ path: [Point], in library: [Drawing]) -> Drawing? {
        let samples = normalize(path)
        guard samples.count == 32 else { return nil }
        var best = 0.14
        var runner = 1.0
        var match: Drawing?
        for drawing in library where drawing.samples.count == 32 {
            let error =
                zip(samples, drawing.samples).reduce(0.0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) } / 32
            if error < best {
                if match != nil { runner = best }
                best = error
                match = drawing
            } else {
                runner = min(runner, error)
            }
        }
        return runner - best > 0.025 ? match : nil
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
