import AppKit
import SwiftUI

enum ToolMode: String, Choice {
    case layout = "Разметка"
    case symbols = "Символы"
    case simulator = "Симулятор"
    case calibration = "Калибровка"
}
struct DynamicsEditor: View {
    @Binding var region: Region
    var body: some View {
        DisclosureGroup(tr("Динамика и вторая ось", "Dynamics and second axis")) {
            scale(tr("Ускорение", "Acceleration"), $region.acceleration, 0...1)
            scale(tr("Сглаживание", "Smoothing"), $region.smoothing, 0...0.85)
            if region[.slide].command.adjustable || region[.slide].command.directional {
                Picker(tr("Поперёк", "Cross axis"), selection: $region.perpendicular) {
                    ForEach(
                        Command.allCases.filter {
                            $0 == .off || ($0 != region[.slide].command && ($0.adjustable || $0.directional))
                        }, id: \.self
                    ) {
                        Text($0.title).tag($0)
                    }
                }
                if region.perpendicular != .off {
                    Text(
                        tr(
                            "Отмена по Esc. Для двух осей начните движение вдоль основной.",
                            "Cancel with Esc. Begin along the primary axis.")
                    ).font(.caption)
                }
            }
        }
    }
}
struct FieldShape: Shape {
    var field: Field
    func path(in rect: CGRect) -> Path {
        if let points = field.outline {
            var path = Path()
            path.addLines(
                points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
            path.closeSubpath()
            return path
        }
        return field.oval ? Path(ellipseIn: rect) : Path(rect)
    }
}
struct Workshop: View {
    @ObservedObject var engine: Engine
    @Binding var profile: Profile
    @State private var mode = ToolMode.layout
    @State private var selection: UUID?
    @State private var drag: Field?
    @State private var draft: Field?
    @State private var freehand = false
    @State private var tracing = false
    @State private var path = [Point]()
    @State private var rule = Rule(command: .open)
    @State private var name = ""
    @State private var trigger = Trigger.slide
    @State private var message = ""
    let width = 420.0, height = 294.0
    var selected: Binding<Field>? {
        guard let id = selection, let value = profile.fields.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { profile.fields.first { $0.id == id } ?? value },
            set: { f in
                if let i = profile.fields.firstIndex(where: { $0.id == id }) { profile.fields[i] = f }
            })
    }
    func point(_ location: CGPoint) -> Point {
        Point(x: max(0, min(1, location.x / width)), y: max(0, min(1, 1 - location.y / height)))
    }
    var drawing: some Gesture {
        DragGesture(minimumDistance: 0).onChanged { event in
            let a = point(event.startLocation)
            let b = point(event.location)
            if mode == .layout && !freehand {
                var field = draft ?? Field(name: tr("Зона ", "Zone ") + String(profile.fields.count + 1))
                field.x = min(a.x, b.x)
                field.y = 1 - max(a.y, b.y)
                field.w = abs(a.x - b.x)
                field.h = abs(a.y - b.y)
                draft = field
            } else if mode != .calibration {
                if !tracing {
                    path = [a]
                    tracing = true
                }
                if path.count < 1024 { path.append(b) }
            }
        }.onEnded { _ in
            tracing = false
            if mode == .layout && freehand {
                var field = Field(name: tr("Контур ", "Shape ") + String(profile.fields.count + 1))
                field.fit(path)
                if field.outline != nil && field.valid {
                    profile.fields.append(field)
                    selection = field.id
                }
                path = []
                freehand = false
            }
            if let field = draft, field.valid {
                profile.fields.append(field)
                selection = field.id
            }
            draft = nil
            if mode == .simulator { engine.simulatePath(path, in: profile) }
        }
    }
    func block(_ original: Field) -> some View {
        let f = drag?.id == original.id ? drag! : original
        let color: Color = engine.liveField == f.id ? .green : selection == f.id ? .cyan : .indigo
        return ZStack {
            FieldShape(field: f).fill(color.opacity(0.35), style: FillStyle(eoFill: true)).overlay(
                FieldShape(field: f).stroke(color))
            Text(f.name).lineLimit(1).font(.caption.bold())
        }.frame(width: f.w * width, height: f.h * height)
            .contentShape(FieldShape(field: f), eoFill: true)
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { e in
                    selection = original.id
                    var moved = original
                    moved.x = min(1 - original.w, max(0, original.x + e.translation.width / width))
                    moved.y = min(1 - original.h, max(0, original.y + e.translation.height / height))
                    drag = moved
                }.onEnded { _ in
                    if let moved = drag, let i = profile.fields.firstIndex(where: { $0.id == original.id }) {
                        profile.fields[i] = moved
                    }
                    drag = nil
                }
            )
            .position(x: (f.x + f.w / 2) * width, y: (f.y + f.h / 2) * height)
            .allowsHitTesting(mode == .layout && !freehand)
    }
    var canvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16).fill(.primary.opacity(0.035))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.18)))
                .contentShape(Rectangle()).gesture(drawing)
            Canvas { ctx, size in
                for i in 1..<20 {
                    for j in 1..<12 {
                        ctx.fill(
                            Path(
                                ellipseIn: CGRect(
                                    x: Double(i) * size.width / 20, y: Double(j) * size.height / 12, width: 1.6,
                                    height: 1.6)), with: .color(.primary.opacity(0.2)))
                    }
                }
                for place in Place.allCases where profile[place].active {
                    let r = profile[place].width
                    let w = size.width
                    let h = size.height
                    let rect: CGRect
                    switch place {
                    case .left: rect = CGRect(x: 0, y: 0, width: w * r, height: h)
                    case .right: rect = CGRect(x: w * (1 - r), y: 0, width: w * r, height: h)
                    case .bottom: rect = CGRect(x: 0, y: h * (1 - r), width: w, height: h * r)
                    case .top: rect = CGRect(x: 0, y: 0, width: w, height: h * r)
                    case .center:
                        rect = CGRect(x: w * (0.5 - r), y: h * (0.5 - r), width: w * 2 * r, height: h * 2 * r)
                    default:
                        rect = CGRect(
                            x: place.leftSide ? 0 : w * (1 - r), y: place.high ? 0 : h * (1 - r), width: w * r,
                            height: h * r)
                    }
                    let border = place == .center ? Path(ellipseIn: rect) : Path(rect)
                    ctx.fill(border, with: .color(place.tint.opacity(0.08)))
                    ctx.stroke(
                        border, with: .color(place.tint.opacity(0.46)),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }.allowsHitTesting(false)
            if profile.fields.isEmpty && mode == .layout && draft == nil && path.isEmpty {
                Label(
                    tr("Протяните, чтобы создать зону", "Drag to draw a zone"), systemImage: "pencil.and.outline"
                ).foregroundStyle(.secondary).allowsHitTesting(false)
            }
            ForEach(profile.fields) { field in block(field) }
            if let field = draft { block(field).allowsHitTesting(false) }
            Path { line in
                for (i, p) in path.enumerated() {
                    let v = CGPoint(x: p.x * width, y: (1 - p.y) * height)
                    if i == 0 { line.move(to: v) } else { line.addLine(to: v) }
                }
            }.stroke(.mint, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)).allowsHitTesting(
                false)
            if let p = engine.point {
                Circle().fill(.white).frame(width: 12, height: 12).position(x: p.x * width, y: (1 - p.y) * height)
                    .allowsHitTesting(false)
            }
        }.frame(width: width, height: height).clipped()
    }
    @ViewBuilder func edit(_ field: Binding<Field>) -> some View {
        let region = field.region
        let t = trigger
        let assignment = Binding(get: { region.wrappedValue[t] }, set: { region.wrappedValue[t] = $0 })
        TextField(tr("Название", "Name"), text: field.name)
        if field.wrappedValue.outline == nil { Toggle(tr("Эллипс", "Ellipse"), isOn: field.oval) }
        scale(tr("Ширина", "Width"), field.w, 0.05...max(0.051, 1 - field.wrappedValue.x))
        scale(tr("Высота", "Height"), field.h, 0.05...max(0.051, 1 - field.wrappedValue.y))
        Picker(tr("Жест", "Gesture"), selection: $trigger) {
            ForEach(Trigger.allCases.filter { $0 != .inward }, id: \.self) { Text($0.title).tag($0) }
        }
        RuleEditor(engine: engine, rule: assignment, slide: t == .slide, center: true).id(
            "\(field.wrappedValue.id)-\(t)")
        if assignment.command.wrappedValue == .favorites { Resources(entries: region.favorites) }
        if t == .slide {
            scale(tr("Скорость", "Speed"), region.speed, 0.4...2)
            DynamicsEditor(region: region)
        }
        HStack {
            Button(tr("На передний план", "Bring to front")) {
                let f = field.wrappedValue
                profile.fields = profile.fields.filter { $0.id != f.id } + [f]
            }
            Button(tr("Удалить", "Delete"), role: .destructive) {
                let id = field.wrappedValue.id
                selection = nil
                profile.fields.removeAll { $0.id == id }
            }
        }
    }
    @ViewBuilder var options: some View {
        switch mode {
        case .layout:
            Text(
                tr(
                    "Протяните мышью по свободному месту. Перетащите зону для перемещения. Верхняя активная область имеет приоритет.",
                    "Drag on empty space to draw. Move a zone by dragging it. The top active area wins."))
            Toggle(tr("Свободный контур", "Freehand outline"), isOn: $freehand)
            HStack {
                Button(tr("+ Зона", "+ Zone")) {
                    let f = Field(name: tr("Зона ", "Zone ") + String(profile.fields.count + 1))
                    profile.fields.append(f)
                    selection = f.id
                }
                if !profile.fields.isEmpty {
                    Menu(tr("Выбрать", "Select")) {
                        ForEach(profile.fields) { f in Button(f.name) { selection = f.id } }
                    }
                }
            }
            if let selected { edit(selected) }
        case .symbols:
            Text(
                tr(
                    "Нарисуйте одним штрихом. Для запуска начните в свободном месте трекпада с зажатой клавишей и поднимите палец.",
                    "Draw one stroke. To run it, hold the modifier, start on unassigned space and lift."))
            TextField(tr("Название", "Name"), text: $name)
            RuleEditor(engine: engine, rule: $rule, step: true)
            Button(tr("Сохранить образец", "Save template")) {
                let samples = Drawing.normalize(path)
                guard samples.count == 32 else {
                    message = tr("Нарисуйте более длинный штрих", "Draw a longer stroke")
                    return
                }
                guard Drawing.match(path, in: profile.symbols) == nil else {
                    message = tr("Похожий жест уже есть", "Similar gesture exists")
                    return
                }
                profile.symbols.append(Drawing(name: name, samples: samples, rule: rule))
                path = []
                name = ""
                message = ""
            }.disabled(name.isEmpty || profile.modifier == .none)
            Text(message).foregroundStyle(.orange)
            ForEach(profile.symbols) { item in
                HStack {
                    Text(item.name)
                    Spacer()
                    Text(item.rule.command.title).foregroundStyle(.secondary)
                    Button("×") { profile.symbols.removeAll { $0.id == item.id } }
                }
            }
        case .simulator:
            Text(
                tr(
                    "Нарисуйте движение мышью. Команды не выполняются.",
                    "Draw with the mouse. Commands will not run."))
            Text(engine.report).foregroundStyle(.mint)
        case .calibration:
            Text(
                tr(
                    "Трижды проведите одним пальцем по нижнему краю физического трекпада без клавиши, каждый раз поднимая палец.",
                    "Slide along the bottom of the physical pad three times without a modifier. Lift between passes."
                ))
            Text("\(engine.calibration.traces.count) / 3")
            if let (protection, speed, depth) = engine.calibration.result {
                Text(
                    tr("Скорость", "Speed") + " \(Int(speed*100))% · " + tr("Зона", "Zone") + " \(Int(depth*100))%"
                )
                Button(tr("Применить к краям профиля", "Apply to profile edges")) {
                    var copy = profile
                    for a in Place.allCases where a.edge != nil {
                        copy[a].speed = speed
                        copy[a].width = depth
                    }
                    profile = copy
                    if profile.modifier == .none {
                        engine.prefs.bare.minimum = protection.minimum
                        engine.prefs.bare.angle = protection.angle
                    } else {
                        engine.prefs.normal.minimum = protection.minimum
                        engine.prefs.normal.angle = protection.angle
                    }
                    mode = .layout
                }
                Text(
                    tr(
                        "Порог и угол изменятся для всех профилей этого режима.",
                        "Travel and angle apply to all profiles in this modifier mode.")
                ).font(.caption)
            }
            Button(tr("Начать заново", "Restart")) { engine.calibration = Calibration() }
        }
    }
    var body: some View {
        HStack(spacing: 24) {
            VStack(spacing: 18) {
                pick("", $mode).labelsHidden().pickerStyle(.segmented)
                canvas
                Text(profile.name.isEmpty ? profile.modifier.title : profile.name).foregroundStyle(.secondary)
            }.frame(width: width)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { options }.frame(
                    maxWidth: .infinity, alignment: .leading
                ).padding(.trailing, 8)
            }
        }.padding(24)
            .onChange(of: mode) { _, next in
                path = []
                engine.calibrating = next == .calibration
            }
            .onDisappear { engine.calibrating = false }
    }
}

struct PerformanceView: View {
    @State private var lastTime = ProcessInfo.processInfo.systemUptime
    @State private var cpu = clock()
    @State private var energy = processEnergy()
    @State private var label = "…"
    var body: some View {
        LabeledContent(tr("Ресурсы", "Resources"), value: label)
            .task {
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                    let now = ProcessInfo.processInfo.systemUptime
                    let used = clock()
                    let percent = 100 * Double(used - cpu) / Double(CLOCKS_PER_SEC) / max(0.001, now - lastTime)
                    var info = mach_task_basic_info()
                    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
                    let result = withUnsafeMutablePointer(to: &info) { ptr in
                        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
                        }
                    }
                    label = String(
                        format: "CPU %.1f%% · RAM %llu MiB", percent,
                        result == 0 ? info.resident_size / 1_048_576 : 0)
                    let measured = processEnergy()
                    if energy > 0 && measured >= energy {
                        label += String(
                            format: " · %.1f mW", Double(measured - energy) / 1e6 / max(0.001, now - lastTime))
                    }
                    energy = measured
                    cpu = used
                    lastTime = now
                }
            }
    }
}

struct Catalog: View {
    @ObservedObject var engine: Engine
    @Binding var selected: UUID?
    @State private var entries = [Recipe]()
    @State private var index = 0
    @State private var confirm = false
    @State private var failure = false
    func load(_ file: URL) {
        do {
            guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) < 128000 else {
                throw CocoaError(.fileReadTooLarge)
            }
            let recipes = try JSONDecoder().decode([Recipe].self, from: Data(contentsOf: file))
            guard !recipes.isEmpty, recipes.allSatisfy({ $0.make() != nil }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            index = 0
            entries = recipes
            failure = false
        } catch { failure = true }
    }
    var body: some View {
        Section(tr("Библиотека", "Library")) {
            if entries.indices.contains(index), let proposed = entries[index].make() {
                Picker(tr("Шаблон", "Template"), selection: $index) {
                    ForEach(entries.indices, id: \.self) { i in Text(entries[i].name).tag(i) }
                }
                Text(proposed.bundle.isEmpty ? tr("Все приложения", "All applications") : proposed.bundle)
                ForEach([Place.top, .right, .bottom, .left], id: \.self) { area in
                    LabeledContent(area.title, value: proposed[area][.slide].command.title)
                }
                if proposed[.bottom][.double_Tap].command != .off {
                    LabeledContent(Trigger.double_Tap.title, value: proposed[.bottom][.double_Tap].command.title)
                }
                Button(tr("Добавить отдельным профилем", "Add as separate profile")) { confirm = true }
                    .alert(
                        tr("Добавить профиль в режиме теста?", "Add profile in test mode?"), isPresented: $confirm
                    ) {
                        Button(tr("Добавить", "Add")) {
                            var copy = proposed
                            let used = engine.prefs.profiles.filter { $0.bundle == copy.bundle }.map(\.modifier)
                            if let key = Modifier.allCases.first(where: { !used.contains($0) && $0 != .none }) {
                                copy.modifier = key
                            } else {
                                copy.enabled = false
                            }
                            engine.testing = true
                            engine.prefs.profiles.append(copy)
                            selected = copy.id
                        }
                        Button(tr("Отмена", "Cancel"), role: .cancel) {}
                    } message: {
                        Text(
                            tr(
                                "Проверьте назначенные действия перед отключением теста.",
                                "Review actions before disabling Test."))
                    }
            }
            Button(tr("Открыть библиотеку JSON…", "Open JSON library…")) {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.json]
                if panel.runModal() == .OK, let url = panel.url { load(url) }
            }
            if failure { Text(tr("Некорректный файл библиотеки", "Invalid library")).foregroundStyle(.orange) }
        }.onAppear {
            if entries.isEmpty, let url = Bundle.main.url(forResource: "Profiles", withExtension: "json") {
                load(url)
            }
        }
    }
}
