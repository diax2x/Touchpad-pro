import Foundation

func tr(_ ru: String, _ en: String) -> String {
    UserDefaults.standard.string(forKey: "language") == "en" ? en : ru
}
protocol Choice: RawRepresentable, CaseIterable, Hashable where RawValue == String {}
extension Choice {
    var title: String {
        tr(rawValue, String(describing: self).replacingOccurrences(of: "_", with: " ").capitalized)
    }
}
enum Modifier: String, Choice, Codable {
    case right_Command = "Правый ⌘"
    case left_Command = "Левый ⌘"
    case option = "Option"
    case control = "Control"
    case shift = "Shift"
    case fn = "Fn"
    case none = "Без клавиши"
}
enum Place: String, Choice, Codable {
    case top = "Сверху"
    case right = "Справа"
    case bottom = "Снизу"
    case left = "Слева"
    case top_Left = "Верхний левый"
    case top_Right = "Верхний правый"
    case bottom_Left = "Нижний левый"
    case bottom_Right = "Нижний правый"
    case center = "Центр"
    var edge: Edge? {
        switch self {
        case .top: return .top
        case .bottom: return .bottom
        case .left: return .left
        case .right: return .right
        default: return nil
        }
    }
    var corner: Bool { edge == nil && self != .center }
    var leftSide: Bool { self == .top_Left || self == .bottom_Left }
    var high: Bool { self == .top_Left || self == .top_Right }
    func distance(_ p: Point) -> Double {
        if let e = edge { return p.distance(e) }
        if self == .center { return hypot(p.x - 0.5, p.y - 0.5) }
        return max(leftSide ? p.x : 1 - p.x, high ? 1 - p.y : p.y)
    }
}
enum Trigger: String, Choice, Codable {
    case slide = "Скольжение"
    case tap = "Касание"
    case double_Tap = "Двойное касание"
    case hold = "Удержание"
    case two_Fingers = "Два пальца"
    case inward = "К центру"
    case outward = "Из центра"
    case circle = "Круг"
    case force = "Сильное нажатие"
}
enum Precision: String, Choice, Codable {
    case smooth = "Плавно"
    case normal = "Обычный"
    case fine = "Точно"
    var step: Double { self == .smooth ? 0 : self == .fine ? 0.01 : 0.0625 }
}
enum Command: String, Choice, Codable {
    case off = "Выключено"
    case running = "Приложения"
    case favorites = "Избранное"
    case windows = "Окна приложения"
    case last_App = "Предыдущее приложение"
    case panel = "Панель"
    case radial = "Круговое меню"
    case sequence = "Последовательность"
    case shortcut = "Сочетание клавиш"
    case volume = "Громкость"
    case mute = "Звук вкл/выкл"
    case outputs = "Аудиовыходы"
    case next_Output = "Сменить аудиовыход"
    case microphone = "Микрофон вкл/выкл"
    case brightness = "Яркость"
    case keyboard = "Подсветка клавиатуры"
    case toggle_Keyboard = "Подсветка вкл/выкл"
    case play_Pause = "Пуск / пауза"
    case next_Track = "Следующий трек"
    case previous_Track = "Предыдущий трек"
    case forward = "Перемотка вперёд"
    case rewind = "Перемотка назад"
    case now_Playing = "Сейчас играет"
    case tabs = "Листать вкладки"
    case next_Tab = "Следующая вкладка"
    case previous_Tab = "Предыдущая вкладка"
    case new_Tab = "Новая вкладка"
    case close_Tab = "Закрыть вкладку"
    case reopen_Tab = "Вернуть вкладку"
    case minimize = "Свернуть"
    case maximize = "Развернуть"
    case close_Window = "Закрыть окно"
    case left_Half = "Левая половина"
    case right_Half = "Правая половина"
    case next_Display = "Следующий монитор"
    case full_Screen = "Полный экран"
    case spaces = "Листать Spaces"
    case left_Space = "Space слева"
    case right_Space = "Space справа"
    case control_Center = "Пункт управления"
    case finder = "Открыть Finder"
    case lock_Screen = "Заблокировать экран"
    case mission_Control = "Mission Control"
    case desktop = "Рабочий стол"
    case app_Expose = "Все окна программы"
    case middle_Click = "Средняя кнопка"
    case zoom = "Масштаб"
    case scroll = "Прокрутка"
    case history = "Назад / вперёд"
    case seek = "Перемотка видео"
    case playback_Speed = "Скорость видео"
    case frames = "По кадрам"
    case open = "Открыть ресурс"
    case player_Volume = "Громкость Music / Spotify"
    var selector: Bool { [.running, .favorites, .windows, .outputs, .panel, .radial].contains(self) }
    var adjustable: Bool { [.volume, .brightness, .keyboard, .player_Volume].contains(self) }
    var directional: Bool {
        [.tabs, .spaces, .zoom, .scroll, .history, .frames, .seek, .playback_Speed].contains(self)
    }
}
struct KeyCombo: Codable, Equatable {
    var code: UInt16 = 0
    var flags: UInt64 = 0
    var label = ""
}
struct Rule: Codable, Equatable {
    var command = Command.off
    var key = KeyCombo()
    var target = ""
    var amount = 0.5
}
struct Resource: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var icon = ""
    var path = ""
}
struct CollectionGroup: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var entries = [Resource]()
    var steps = [Rule]()
}
struct Region: Codable {
    var gain: Double?, damping: Double?, second: Command?
    var width = 0.14
    var speed = 1.0
    var precision = Precision.smooth
    var rules = [String: Rule]()
    var favorites = [Resource]()
    subscript(_ t: Trigger) -> Rule {
        get { rules[t.rawValue] ?? Rule() }
        set { rules[t.rawValue] = newValue }
    }
    var active: Bool { rules.values.contains { $0.command != .off } }
    static func standard(_ p: Place, legacy: Settings = Settings()) -> Region {
        guard let e = p.edge else { return Region() }
        let z = legacy[e]
        var r = Region(width: z.width, speed: z.speed)
        r[.slide] = Rule(
            command: z.action == .disabled
                ? .off : Command.allCases.first { String(describing: $0) == z.action.rawValue } ?? .off)
        r.favorites = z.apps.map { Resource(path: $0) }
        return r
    }
}
struct Profile: Codable, Identifiable {
    var layout: [Field]?, drawings: [Drawing]?
    var id = UUID()
    var name = ""
    var enabled = true
    var modifier = Modifier.right_Command
    var bundle = ""
    var device = ""
    var zones = [String: Region]()
    subscript(_ p: Place) -> Region {
        get { zones[p.rawValue] ?? Region() }
        set { zones[p.rawValue] = newValue }
    }
    init(_ legacy: Settings = Settings()) {
        for p in Place.allCases { self[p] = .standard(p, legacy: legacy) }
    }
    func matches(_ point: Point) -> [Place] {
        let areas = Place.allCases.filter { self[$0].active && $0.distance(point) <= self[$0].width }
        if let c = areas.first(where: { $0.corner }) { return [c] }
        return areas.sorted { $0.distance(point) < $1.distance(point) }
    }
}
struct Protection: Codable {
    var delay = 0.12
    var minimum = 0.014
    var angle = 45.0
    var palm = true
    func allows(_ dx: Double, _ dy: Double, vertical: Bool) -> Bool {
        let along = abs(vertical ? dy : dx)
        let across = abs(vertical ? dx : dy)
        return along >= minimum && atan2(across, along) <= angle * .pi / 180 + 1e-8
    }
}
enum DisplayTarget: String, Choice, Codable {
    case built_In = "Встроенный"
    case cursor = "Под курсором"
    case all = "Все совместимые"
}
enum Style: String, Choice, Codable {
    case glass = "Стекло"
    case minimal = "Минимализм"
    case vertical = "Вертикальный"
    case horizontal = "Горизонтальный"
    case ring = "Кольцо"
    case notch = "У выреза"
}
enum Position: String, Choice, Codable {
    case center = "Центр"
    case left = "Слева"
    case right = "Справа"
    case bottom = "Внизу"
    case cursor = "У курсора"
    case notch = "Сверху"
}
struct Appearance: Codable {
    var glassOptions: GlassSettings?
    var glass: GlassSettings {
        get { glassOptions ?? GlassSettings() }
        set { glassOptions = newValue }
    }
    var thumbnails: Bool?, windowMode: Bool?, pulse: Int?
    var style = Style.horizontal
    var position = Position.center
    var size = 58.0
    var radius = 24.0
    var opacity = 0.94
    var gap = 6.0
    var hue = 0.58
    var names = true
}
struct Feedback: Codable {
    var start = false, step = false, selection = true, limit = true, cancel = true
}
struct Preferences: Codable {
    var profiles = [Profile]()
    var panels = [CollectionGroup]()
    var macros = [CollectionGroup]()
    var normal = Protection()
    var bare = Protection(delay: 0.65, minimum: 0.045, angle: 25)
    var feedback = Feedback()
    var appearance = Appearance()
    var interval = 0.32
    var display = DisplayTarget.built_In
    var excluded = "", hidden = "", pinned = "", onlyDevice = ""
    var games = false, fullscreen = false, currentSpace = false, skipMinimized = false
    init(_ legacy: Settings) { profiles = [Profile(legacy)] }
    func resolve(_ app: String, _ device: String, _ keys: Set<Modifier>) -> Profile? {
        var best: Profile?
        var score = -1
        for p in profiles
        where p.enabled && (p.bundle.isEmpty || p.bundle == app) && (p.device.isEmpty || p.device == device)
            && keys.contains(p.modifier)
        {
            let priority = (p.bundle.isEmpty ? 0 : 2) + (p.device.isEmpty ? 0 : 1)
            if priority > score {
                score = priority
                best = p
            }
        }
        return best
    }
}
enum Preset: String, Choice, Codable {
    case standard = "Стандартный"
    case developer = "Разработчик"
    case designer = "Дизайнер"
    case quick_Corners = "Быстрые углы"
    case player = "Просмотр видео"
    case video = "Видеомонтаж"
    case office = "Офис"
    case media = "Мультимедиа"
    case custom = "Свой"
    func make(_ legacy: Settings) -> Profile {
        var p = Profile(legacy)
        p.name = title
        let actions: [Command]
        switch self {
        case .standard: return p
        case .developer: actions = [.tabs, .scroll, .favorites, .zoom]
        case .designer: actions = [.zoom, .brightness, .running, .scroll]
        case .quick_Corners:
            p[.top_Left][.tap] = Rule(command: .mission_Control)
            p[.top_Right][.tap] = Rule(command: .control_Center)
            p[.bottom_Left][.tap] = Rule(command: .finder)
            p[.bottom_Right][.hold] = Rule(command: .lock_Screen)
            return p
        case .player:
            actions = [.playback_Speed, .volume, .seek, .brightness]
            p[.bottom][.double_Tap] = Rule(command: .play_Pause)
        case .video: actions = [.frames, .volume, .zoom, .brightness]
        case .office: actions = [.tabs, .scroll, .running, .history]
        case .media: actions = [.next_Track, .volume, .play_Pause, .keyboard]
        case .custom: actions = Array(repeating: .off, count: 4)
        }
        for (area, cmd) in zip(Place.allCases, actions) { p[area][.slide] = Rule(command: cmd) }
        return p
    }
}

extension Modifier {
    var bit: Int32 { self == .none ? 0 : 1 << Self.allCases.firstIndex(of: self)! }
    static func held(_ flags: Int32) -> Set<Modifier> {
        flags == 0 ? [.none] : Set(allCases.filter { $0.bit & flags != 0 })
    }
}
struct Motion {
    let start: Point
    let time: Double
    let candidates: [Place]
    var last: Point
    var area: Place?
    var fired = false
    var moved = false
    var vertical = false
    var residual = 0.0
    var turn = 0.0
    var heading: Double?
    var vertex: Point
    init(_ p: Point, _ t: Double, _ profile: Profile, custom: Bool = false) {
        start = p
        last = p
        vertex = p
        time = t
        candidates = custom ? [.center] : profile.matches(p)
    }
    func cancelsSelection(_ p: Point, from active: Place, profile: Profile) -> Bool {
        guard active != .center, candidates.contains(active) else { return false }
        let distance = active.distance(p)
        return distance > profile[active].width && distance - active.distance(start) >= 0.13
    }
    mutating func update(_ p: Point, profile: Profile, protection: Protection, time now: Double) -> (
        Place, Trigger, Double
    )? {
        guard !fired, let first = candidates.first else { return nil }
        let dx = p.x - start.x
        let dy = p.y - start.y
        let travel = hypot(dx, dy)
        moved = moved || travel >= protection.minimum
        if !moved && now - time >= 0.52 && profile[first][.hold].command != .off {
            fired = true
            return (first, .hold, 0)
        }
        guard moved else { return nil }
        if profile[first][.circle].command != .off {
            if hypot(p.x - vertex.x, p.y - vertex.y) > 0.025 {
                let angle = atan2(p.y - vertex.y, p.x - vertex.x)
                if let h = heading { turn += atan2(sin(angle - h), cos(angle - h)) }
                heading = angle
                vertex = p
            }
            if abs(turn) > 5.1 && travel < 0.09 {
                fired = true
                return (first, .circle, turn)
            }
        }
        if area == nil {
            if first == .center && profile[first][.outward].command != .off && travel > 0.24 {
                fired = true
                return (first, .outward, travel)
            }
            if first != .center && profile[first][.inward].command != .off
                && first.distance(p) - first.distance(start) > 0.12
            {
                fired = true
                return (first, .inward, travel)
            }
            let matches = candidates.filter { place in
                guard profile[place][.slide].command != .off else { return false }
                guard let e = place.edge else { return true }
                return protection.allows(dx, dy, vertical: e.vertical)
                    || (profile[place].perpendicular != .off && protection.allows(dx, dy, vertical: !e.vertical))
            }
            guard let chosen = matches.first(where: { $0.edge?.vertical == (abs(dy) > abs(dx)) }) ?? matches.first
            else { return nil }
            area = chosen
            vertical = chosen.edge?.vertical ?? (abs(dy) > abs(dx))
        }
        guard let a = area else { return nil }
        let delta = vertical ? p.y - last.y : p.x - last.x
        last = p
        return (a, .slide, delta * profile[a].speed)
    }
    mutating func quantize(_ delta: Double, step: Double) -> Double {
        guard step > 0 else { return delta }
        residual += delta
        let output = (residual / step).rounded(.towardZero) * step
        residual -= output
        return output
    }
}

extension Preferences {
    static let maxProfiles = 128
    static let maxSteps = 128

    static func checked(_ data: Data) throws -> Preferences {
        let invalid = CocoaError(.fileReadCorruptFile)
        guard data.count <= 4_000_000 else { throw invalid }
        let p = try JSONDecoder().decode(Self.self, from: data)
        let a = p.appearance
        guard (0...1).contains(a.glass.density), (0...1).contains(a.glass.intensity),
            (0...1).contains(a.glass.backdrop), (12...34).contains(a.glass.curvature)
        else { throw invalid }
        guard (1...maxProfiles).contains(p.profiles.count), Set(p.profiles.map(\.id)).count == p.profiles.count,
            (0.15...0.7).contains(p.interval), (32...90).contains(a.size), (0.35...1).contains(a.opacity),
            (0...38).contains(a.radius), (0...24).contains(a.gap), (0...1).contains(a.hue)
        else { throw invalid }
        for g in [p.bare, p.normal] {
            guard (0...2).contains(g.delay), (0.01...0.12).contains(g.minimum), (10...75).contains(g.angle) else {
                throw invalid
            }
        }
        func valid(_ r: Rule) -> Bool { (0...1).contains(r.amount) && r.key.code < 128 && r.key.flags <= 0xffffff }
        func unique(_ entries: [Resource]) -> Bool { Set(entries.map(\.id)).count == entries.count }
        for profile in p.profiles {
            guard Set(profile.fields.map(\.id)).count == profile.fields.count,
                profile.fields.allSatisfy({ $0.valid }),
                Set(profile.symbols.map(\.id)).count == profile.symbols.count,
                profile.symbols.allSatisfy({ d in
                    d.samples.count == 32 && valid(d.rule) && !d.rule.command.selector
                        && d.samples.allSatisfy { abs($0.x) <= 1.001 && abs($0.y) <= 1.001 }
                })
            else { throw invalid }
            for z in Array(profile.zones.values) + profile.fields.map(\.region) {
                guard (0...1).contains(z.acceleration), (0...0.85).contains(z.smoothing),
                    z.perpendicular == .off || z.perpendicular.directional || z.perpendicular.adjustable
                else { throw invalid }
                guard (0.07...0.30).contains(z.width), (0.4...2).contains(z.speed),
                    z.rules.values.allSatisfy(valid), unique(z.favorites)
                else { throw invalid }
            }
        }
        let groups = p.panels + p.macros
        guard Set(groups.map(\.id)).count == groups.count else { throw invalid }
        for group in groups {
            guard unique(group.entries), group.steps.count <= maxSteps,
                group.steps.allSatisfy({ valid($0) && $0.command != .sequence && !$0.command.selector })
            else { throw invalid }
        }
        return p
    }
}

enum ThemeMode: String, Choice, Codable {
    case system = "Системная"
    case light = "Светлая"
    case dark = "Тёмная"
}
enum PaneMaterial: String, Choice, Codable {
    case regular = "Стандартное"
    case clear = "Прозрачное"
    case frosted = "Матовое"
}
struct GlassSettings: Codable, Equatable {
    var theme = ThemeMode.system
    var material = PaneMaterial.regular
    var intensity = 0.14
    var density = 0.35
    var backdrop = 0.52
    var curvature = 24.0
}
