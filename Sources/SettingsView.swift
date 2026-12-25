import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, Choice {
    case zones = "Зоны"
    case studio = "Студия"
    case profiles = "Профили"
    case panels = "Панели"
    case controls = "Управление"
    case appearance = "Оформление"
    case system = "Система"
}
extension Place {
    var tint: Color {
        switch self {
        case .left: return .orange
        case .right: return .teal
        case .top: return .indigo
        case .bottom: return .blue
        case .center: return .secondary
        default: return .purple
        }
    }
}
extension Command {
    var glyph: String {
        switch self {
        case .running: return "macwindow.on.rectangle"
        case .favorites: return "star.fill"
        case .volume, .player_Volume: return "speaker.wave.2.fill"
        case .brightness: return "sun.max.fill"
        case .keyboard: return "keyboard"
        case .off: return "plus"
        case .radial: return "circle.grid.3x3"
        case .tabs: return "square.on.square"
        default: return "bolt.fill"
        }
    }
}
struct Pad: View {
    @ObservedObject var engine: Engine
    let profile: Profile
    @Binding var selected: Place
    @State private var hover: Place?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.colorScheme) var scheme
    var look: Appearance { engine.prefs.appearance }
    func zone(_ place: Place, _ w: Double, _ h: Double) -> some View {
        let region = profile[place]
        let command = region[.slide].command
        let side = place.edge?.vertical == true
        let active = (engine.live ?? selected) == place
        let gap = 7.0
        let top = max(37, h * profile[.top].width)
        let bottom = max(37, h * profile[.bottom].width)
        let edgeHeight = place == .top ? top : bottom
        let corner = min(48.0, min(top, bottom))
        let width =
            place.corner
            ? corner : place == .center ? 144 : side ? max(36, w * region.width) : w - 2 * (corner + gap)
        let height =
            place.corner ? corner : place == .center ? 84 : side ? h - top - bottom - 2 * gap : edgeHeight
        let x =
            place.corner
            ? (place.leftSide ? width / 2 : w - width / 2)
            : place == .left ? width / 2 : place == .right ? w - width / 2 : w / 2
        let y =
            place.corner
            ? (place.high ? top / 2 : h - bottom / 2)
            : place == .top ? height / 2 : place == .bottom ? h - height / 2 : (h + top - bottom) / 2
        let color = place == .center || active ? look.accent : place.tint
        let shape = RoundedRectangle(cornerRadius: min(18, min(width, height) * 0.43), style: .continuous)
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) { selected = place }
        } label: {
            Group {
                if place == .center {
                    VStack(spacing: 6) {
                        Image(systemName: region.active ? command.glyph : "command").font(
                            .system(size: 28, weight: .medium))
                        Text(profile.modifier.title).font(.callout.weight(.medium))
                    }
                } else if place.corner {
                    Image(
                        systemName: region.active
                            ? (command == .off ? "smallcircle.filled.circle" : command.glyph) : "plus"
                    ).font(.system(size: 14, weight: .medium))
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: command.glyph).font(.system(size: 16, weight: .medium))
                        if !side { Text(command.title).fontWeight(.semibold).lineLimit(1) }
                    }
                }
            }
            .foregroundStyle(
                active ? Color.white : region.active || place == .center ? Color.primary : Color.secondary
            )
            .frame(width: width, height: height)
            .background {
                if active {
                    shape.fill(color.gradient).shadow(color: color.opacity(0.32), radius: 7, y: 3)
                } else {
                    shape.fill(color.opacity(region.active ? 0.13 : 0))
                    shape.fill(.primary.opacity(hover == place ? 0.11 : 0.045))
                }
            }
            .overlay(shape.strokeBorder(.white.opacity(scheme == .dark ? 0.16 : 0.55)))
            .contentShape(shape)
        }.buttonStyle(.plain)
            .help(place.title + " · " + command.title).accessibilityLabel(place.title)
            .onHover { if $0 { hover = place } else if hover == place { hover = nil } }
            .position(x: x, y: y)
    }
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                ForEach(Place.allCases, id: \.self) { zone($0, w, h) }
                ForEach(profile.fields) { field in
                    FieldShape(field: field).fill(
                        Color.teal.opacity(engine.liveField == field.id ? 0.85 : 0.26)
                    )
                    .overlay(Text(field.name).font(.caption2).lineLimit(1))
                    .frame(width: w * field.w, height: h * field.h)
                    .position(x: w * (field.x + field.w / 2), y: h * (field.y + field.h / 2)).allowsHitTesting(
                        false)
                }
                if let p = engine.point {
                    Circle().fill(.white).frame(width: 14, height: 14).padding(5).background(
                        look.accent.opacity(0.5), in: Circle()
                    ).shadow(radius: 4)
                        .position(x: p.x * w, y: (1 - p.y) * h).allowsHitTesting(false)
                }
            }
        }.aspectRatio(1.56, contentMode: .fit).padding(12)
            .pane(look, radius: look.glass.curvature + 4)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: engine.live)
    }
}

private enum TourStep: Int, CaseIterable {
    case key, area, action
    var title: String {
        switch self {
        case .key: return tr("Выберите клавишу", "Choose a key")
        case .area: return tr("Выберите зону", "Pick an area")
        case .action: return tr("Назначьте действие", "Assign an action")
        }
    }
    var hint: String {
        switch self {
        case .key:
            return tr(
                "В «Активации» выберите клавишу для всего профиля. Правый ⌘ находится справа от пробела.",
                "Activation sets the key for this profile. Right ⌘ is next to the space bar.")
        case .area:
            return tr(
                "Нажмите на край, угол или центр схемы. Для избранного попробуйте нижний край.",
                "Click an edge, corner or the center. Try the bottom edge for favorites.")
        case .action:
            return tr(
                "Выберите жест и действие. Настройки сохраняются сразу. После «Готово» нажмите «Тест» для проверки.",
                "Choose a gesture and action. Changes save instantly. After Done, use Test to preview gestures."
            )
        }
    }
}

extension View {
    fileprivate func spotlight(_ active: Bool, _ color: Color, radius: CGFloat = 14) -> some View {
        overlay {
            if active {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(color, lineWidth: 2.5).padding(radius == 8 ? -3 : 1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var engine: Engine
    @AppStorage("language") var language = "ru"
    @AppStorage("trained") var trained = false
    @State private var page = Page.zones
    @State private var selected = Place.bottom
    @State private var trigger = Trigger.slide
    @State private var profileID: UUID?
    @State private var startup = SMAppService.mainApp.status == .enabled
    @State private var problem: String?
    @State private var tour: TourStep?
    @State private var tutorial = false
    @State private var preset = Preset.standard
    @State private var incoming: Preferences?
    var profile: Binding<Profile> {
        let id = profileID ?? engine.prefs.profiles.first?.id
        return Binding(
            get: { engine.prefs.profiles.first { $0.id == id } ?? engine.prefs.profiles.first ?? Profile() },
            set: { new in
                if let i = engine.prefs.profiles.firstIndex(where: { $0.id == new.id }) {
                    engine.prefs.profiles[i] = new
                }
            })
    }
    var region: Binding<Region> {
        let target = profile
        let place = selected
        return Binding(get: { target.wrappedValue[place] }, set: { target.wrappedValue[place] = $0 })
    }
    var rule: Binding<Rule> {
        let target = region
        let t = trigger
        return Binding(get: { target.wrappedValue[t] }, set: { target.wrappedValue[t] = $0 })
    }
    var profiles: some View {
        Picker(
            tr("Профиль", "Profile"),
            selection: Binding(get: { profile.wrappedValue.id }, set: { profileID = $0 })
        ) {
            ForEach(engine.prefs.profiles) { p in Text(p.name.isEmpty ? p.modifier.title : p.name).tag(p.id) }
        }
    }
    var look: Appearance {
        var value = engine.prefs.appearance
        if CommandLine.arguments.contains("--check") {
            if CommandLine.arguments.contains("--light") { value.glass.theme = .light }
            if CommandLine.arguments.contains("--dark") { value.glass.theme = .dark }
            if CommandLine.arguments.contains("--clear") { value.glass.material = .clear }
        }
        return value
    }
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 18) {
                NavigationRail(page: $page, engine: engine, compact: geometry.size.width < 1080)
                VStack(spacing: 12) {
                    if let tour, page == .zones {
                        tourBar(tour)
                    } else {
                        SettingsTopBar(page: page, startTour: startTour, engine: engine)
                    }
                    Group {
                        switch page {
                        case .zones: zones
                        case .studio: Workshop(engine: engine, profile: profile)
                        case .profiles: profilePage
                        case .panels:
                            Form {
                                Section {
                                    HStack {
                                        Text(
                                            engine.prefs.panels.isEmpty
                                                ? tr(
                                                    "Нажмите «Создать панель», раскройте её и добавьте приложения.",
                                                    "Click Create panel, expand it and add apps.")
                                                : tr(
                                                    "Откройте настройки центра трекпада и выберите «Круговое меню».",
                                                    "Open the center zone settings and choose Radial.")
                                        )
                                        .fixedSize(horizontal: false, vertical: true)
                                        Spacer()
                                        Button(tr("К настройке жеста", "Set up gesture")) {
                                            page = .zones
                                            selected = .center
                                            trigger = .slide
                                            tour = .action
                                        }.disabled(engine.prefs.panels.isEmpty)
                                    }
                                }
                                GroupEditor(engine: engine, groups: $engine.prefs.panels, macros: false)
                                GroupEditor(engine: engine, groups: $engine.prefs.macros, macros: true)
                            }
                        case .controls: controls
                        case .appearance: appearance
                        case .system: system
                        }
                    }.formStyle(.grouped).scrollContentBackground(.hidden).frame(
                        maxWidth: .infinity, maxHeight: .infinity
                    )
                    .background { if page != .zones { Color.clear.pane(look) } }
                    .clipShape(RoundedRectangle(cornerRadius: look.glass.curvature))

                    HStack {
                        Circle().fill(engine.connected ? Color.mint : Color.gray).frame(width: 8, height: 8)
                        Text(
                            engine.paused != nil
                                ? tr("Пауза", "Paused")
                                : !engine.config.enabled
                                    ? tr("Выключено", "Disabled")
                                    : !engine.connected
                                        ? tr("Нет трекпада", "No trackpad")
                                        : engine.testing
                                            ? (engine.report.isEmpty
                                                ? tr(
                                                    "Тест без запуска команд", "Test without executing actions")
                                                : engine.report)
                                            : engine.pressed
                                                ? tr("Жест активен", "Gesture active")
                                                : engine.seenTouch
                                                    ? tr("Касания распознаются", "Touch detected")
                                                    : tr("Коснитесь трекпада", "Touch the trackpad")
                        ).lineLimit(1)
                        Spacer()
                        if engine.connected && !engine.filtering {
                            Button {
                                engine.requestPermission()
                            } label: {
                                Label(
                                    tr("Разрешить фиксацию курсора", "Allow cursor lock"),
                                    systemImage: "lock.open"
                                )
                            }.glassButton()
                        } else if engine.filtering {
                            Label(tr("Фильтр активен", "Filter active"), systemImage: "checkmark.circle")
                        }
                        Button {
                            engine.reconnect()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }.glassButton().help(
                            tr(
                                "Переподключить трекпад, если жесты не распознаются",
                                "Reconnect the trackpad if gestures stop responding"))
                    }.padding(.horizontal, 14).frame(height: 42).foregroundStyle(.primary.opacity(0.82))
                }
            }.padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 8)
        }
        .frame(minWidth: 960, minHeight: 605)
        .background(Aurora(look: look))
        .preferredColorScheme(look.scheme)
        .onChange(of: look.glass.theme, initial: true) { _, _ in
            NSApp.appearance = look.scheme.map { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua)! }
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("CheckPage"))) { event in
            if let next = event.object as? Page { page = next }
        }
        .onAppear {
            if !trained && !CommandLine.arguments.contains("--check") { startTour() }
        }
        .onChange(of: page) { _, next in
            if next != .zones && tour != nil { finishTour() }
        }
        .onChange(of: language) { _, _ in
            engine.report = ""
            NotificationCenter.default.post(name: .init("LocaleChanged"), object: nil)
        }
        .sheet(isPresented: $tutorial) { welcome }
        .alert("Touchpad Pro", isPresented: Binding(get: { problem != nil }, set: { _ in problem = nil })) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
        .alert(
            tr("Заменить профили и настройки?", "Replace profiles and preferences?"),
            isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }),
            presenting: incoming
        ) { candidate in
            Button(tr("Импортировать", "Import")) {
                engine.beginProfileReview()
                engine.prefs = candidate
                profileID = nil
                incoming = nil
            }
            Button(tr("Отмена", "Cancel"), role: .cancel) { incoming = nil }
        } message: { _ in
            Text(
                tr(
                    "Импортируйте только доверенные файлы. Настройки могут открывать файлы и запускать команды. Сначала включится тестовый режим.",
                    "Use trusted files only. Settings may open files and trigger commands. Test mode will be enabled."
                ))
        }
    }
    private func startTour() {
        page = .zones
        tour = .key
    }
    private func finishTour() {
        trained = true
        tour = nil
    }
    private func tourBar(_ current: TourStep) -> some View {
        HStack(spacing: 12) {
            Text("\(current.rawValue + 1)/\(TourStep.allCases.count)")
                .font(.subheadline.monospacedDigit().bold()).foregroundStyle(look.accent)
                .frame(width: 42, height: 42).background(look.accent.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(current.title).font(.headline)
                Text(
                    current == .action && selected == .center && trigger == .slide
                        ? tr(
                            "Для панели выберите «Круговое меню», затем свой «Список». Отмена выбора — Esc.",
                            "For a panel, choose Radial, then select your List. Press Esc to cancel.")
                        : current.hint
                ).font(.callout).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let previous = TourStep(rawValue: current.rawValue - 1) {
                Button {
                    tour = previous
                } label: {
                    Image(systemName: "chevron.left")
                }
                .help(tr("Назад", "Back")).accessibilityLabel(tr("Назад", "Back"))
            } else {
                Picker("Language", selection: $language) {
                    Text("RU").tag("ru")
                    Text("EN").tag("en")
                }.labelsHidden().frame(width: 68)
            }
            Button(tr("Пропустить", "Skip"), action: finishTour).buttonStyle(.plain)
                .help(tr("Закрыть обучение и сохранить настройки", "Close the tutorial and keep your settings"))
            Button(current == .action ? tr("Готово", "Done") : tr("Далее", "Next")) {
                if let next = TourStep(rawValue: current.rawValue + 1) { tour = next } else { finishTour() }
            }.buttonStyle(.borderedProminent).tint(look.accent)
        }.padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 62).pane(look)
    }
    #if RELEASE_UPDATES
        @State private var autoChecks = false
        var updateToggle: some View {
            Toggle(
                tr("Автоматически проверять обновления на GitHub", "Automatically check GitHub for updates"),
                isOn: $autoChecks
            )
            .onAppear { autoChecks = (NSApp.delegate as? Delegate)?.checksUpdates ?? false }
            .onChange(of: autoChecks) { _, value in (NSApp.delegate as? Delegate)?.checksUpdates = value }
        }
    #endif
    var loginToggle: some View {
        Toggle(
            tr("Запуск при входе", "Launch at login"),
            isOn: Binding(
                get: { startup },
                set: { value in
                    do {
                        if value {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                        startup = SMAppService.mainApp.status == .enabled
                        if value && !startup { SMAppService.openSystemSettingsLoginItems() }
                    } catch {
                        if tutorial {
                            setupError = error.localizedDescription
                        } else {
                            problem = error.localizedDescription
                        }
                    }
                })
        )
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            startup = SMAppService.mainApp.status == .enabled
        }
    }
    @State private var step = 0
    @State private var setupError: String?
    @State private var trusted = AXIsProcessTrusted()
    private var ready: Bool {
        trusted && engine.connected && engine.filtering && engine.paused == nil && engine.config.enabled
    }
    func statusRow(_ name: String, _ ok: Bool) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? Color.green : Color.orange)
            Text(name)
            Spacer()
            Text(ok ? tr("Готово", "Ready") : tr("Проверьте", "Check")).foregroundStyle(.secondary)
        }
    }
    var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 46, height: 46)
                Text("Touchpad Pro").font(.headline)
                Spacer()
                Picker("Language", selection: $language) {
                    Text("RU").tag("ru")
                    Text("EN").tag("en")
                }.pickerStyle(.segmented).labelsHidden().frame(width: 90)
            }
            ProgressView(value: Double(step + 1), total: 4)
            Text(
                [
                    tr("Начнём с трекпада", "Meet your trackpad"), tr("Фиксация курсора", "Pointer lock"),
                    tr("Попробуйте жест", "Try a gesture"), tr("Последний шаг", "One last step"),
                ][step]
            ).font(.largeTitle.bold())
            VStack(alignment: .leading, spacing: 14) {
                switch step {
                case 0:
                    Text(
                        tr(
                            "Удерживайте правый ⌘ и проводите пальцем вдоль края трекпада. Каждый край можно настроить отдельно.",
                            "Hold right ⌘ and slide along a trackpad edge. You can customize each edge."))
                    if UserDefaults.standard.data(forKey: "profilesV1") == nil {
                        pick(tr("Набор", "Preset"), $preset)
                        Text(tr("Набор сохранится после завершения.", "Your preset is saved when you finish."))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(
                            tr(
                                "Упражнение с правым ⌘ не изменит ваши жесты.",
                                "Practicing with right ⌘ keeps your bindings intact.")
                        ).foregroundStyle(.secondary)
                    }
                case 1:
                    statusRow(tr("Трекпад", "Trackpad"), engine.connected)
                    statusRow(tr("Универсальный доступ", "Accessibility"), trusted)
                    statusRow(tr("Фильтр курсора", "Pointer filter"), engine.filtering)
                    if !engine.config.enabled || engine.paused != nil {
                        Button(tr("Включить жесты", "Enable gestures")) {
                            engine.config.enabled = true
                            engine.pause(0)
                        }
                    } else if !engine.connected || (trusted && !engine.filtering) {
                        Button(tr("Переподключить трекпад", "Reconnect trackpad")) { engine.reconnect() }
                    }
                    if !trusted {
                        Text(
                            tr(
                                "Разрешите Touchpad Pro управлять курсором и окнами. Включите установленную копию в списке и вернитесь сюда.",
                                "Allow Touchpad Pro to control the pointer and windows. Enable the installed copy in the list and return here."
                            ))
                        Button(tr("Открыть универсальный доступ…", "Open Accessibility…")) {
                            engine.requestPermission()
                        }
                    }
                case 2:
                    Text(
                        tr(
                            "Зажмите ⌘ справа от пробела и проведите одним пальцем вдоль нижней полосы. В этом упражнении команды не выполняются.",
                            "Hold ⌘ to the right of Space and slide one finger along the bottom strip. No commands run during practice."
                        ))
                    GeometryReader { geo in
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 16).fill(.primary.opacity(0.06))
                            Rectangle().fill(look.accent.opacity(0.28)).frame(height: geo.size.height * 0.18)
                            Image(systemName: "arrow.left.and.right").padding(.bottom, 4)
                        }.clipShape(RoundedRectangle(cornerRadius: 16))
                        if let p = engine.point {
                            Circle().fill(look.accent).frame(width: 14, height: 14)
                                .position(x: p.x * geo.size.width, y: (1 - p.y) * geo.size.height)
                        }
                    }.frame(width: 250, height: 144).frame(maxWidth: .infinity)
                    Text(
                        engine.practiceDone
                            ? tr("Получилось! Отпустите ⌘.", "Gesture detected! Release ⌘.")
                            : engine.pressed
                                ? tr("Теперь проведите пальцем", "Now slide your finger")
                                : tr("Жду правый ⌘", "Waiting for right ⌘")
                    ).bold()
                default:
                    statusRow(tr("Жесты и фильтр курсора", "Gestures and pointer filter"), ready)
                    if !ready {
                        Text(tr("Завершите настройку в разделе «Система».", "Finish setup in System."))
                    }
                    loginToggle
                    #if RELEASE_UPDATES
                        updateToggle
                    #endif
                    if let setupError { Text(setupError).foregroundStyle(.red) }
                    Text(
                        tr(
                            "После закрытия окна приложение останется в строке меню. Для отмены выбора нажмите Esc до отпускания ⌘.",
                            "Closing this window leaves the app in the menu bar. Press Esc before releasing ⌘ to cancel a selection."
                        ))
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(20).pane(look)
            HStack {
                if step > 0 { Button(tr("Назад", "Back")) { move(to: step - 1) } }
                Spacer()
                Button(tr("Пропустить обучение", "Skip tutorial")) { tutorial = false }
                if step == 1 && !ready || step == 2 && !engine.practiceDone {
                    Button(tr("Без этого шага", "Skip step")) { move(to: step + 1) }
                }
                Button(step == 3 ? tr("Готово", "Done") : tr("Далее", "Continue")) {
                    if step < 3 {
                        move(to: step + 1)
                        return
                    }
                    if preset != .standard
                        && UserDefaults.standard.data(forKey: "profilesV1") == nil
                    {
                        let new = preset.make(engine.defaults)
                        engine.prefs.profiles = [new]
                        profileID = new.id
                    }
                    trained = true
                    tutorial = false
                }.keyboardShortcut(.defaultAction).disabled(
                    step == 1 && !ready || step == 2 && (!engine.practiceDone || engine.pressed))
            }
        }.padding(28).frame(width: 520).background(Aurora(look: look)).tint(look.accent)
            .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
                trusted = AXIsProcessTrusted()
            }
            .onDisappear {
                move(to: 0)
                setupError = nil
            }
    }
    private func move(to next: Int) {
        engine.practicing = next == 2
        step = next
    }
    var zones: some View {
        HStack(spacing: 20) {
            VStack(spacing: 20) {
                VStack(spacing: 12) {
                    HStack {
                        Image(systemName: "person.crop.circle").foregroundStyle(look.accent)
                        Text(tr("Профиль", "Profile"))
                        Spacer()
                        profiles.labelsHidden()
                    }
                    Divider()
                    HStack {
                        Image(systemName: "keyboard").foregroundStyle(look.accent)
                        Text(tr("Активация", "Activation"))
                        Spacer()
                        pick("", profile.modifier).labelsHidden()
                            .help(
                                tr(
                                    "Удерживайте эту клавишу во время жеста. Настройка действует на весь профиль.",
                                    "Hold this key while gesturing. Applies to this profile."))
                    }.padding(.horizontal, 4).spotlight(tour == .key, look.accent, radius: 8)
                }.padding(18).pane(look)
                Spacer(minLength: 0)
                Pad(engine: engine, profile: profile.wrappedValue, selected: $selected)
                    .spotlight(tour == .area, look.accent, radius: look.glass.curvature + 4)
                    .frame(maxWidth: 600, maxHeight: 385)
                Text(tr("Выберите край, угол или центр трекпада", "Select an edge, corner or the center")).font(
                    .callout
                ).foregroundStyle(.primary.opacity(0.78))
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        HStack {
                            Circle().fill(selected.tint).frame(width: 11, height: 11)
                            Text(selected.title).font(.title2.bold())
                            Spacer()
                            Button {
                                region.wrappedValue = .standard(selected, legacy: engine.defaults)
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                            }.glassButton().help(tr("Сбросить зону", "Reset zone"))
                        }
                        scale(tr("Размер", "Size"), region.width, 0.07...0.30)
                        Picker(tr("Жест", "Gesture"), selection: $trigger) {
                            ForEach(Trigger.allCases, id: \.self) { t in
                                Text((region.wrappedValue[t].command == .off ? "" : "• ") + t.title).tag(t)
                                    .disabled(
                                        (t == .outward && selected != .center)
                                            || (t == .inward && selected == .center)
                                    )
                            }
                        }.onChange(of: selected) { _, _ in trigger = .slide }
                            .help(
                                tr(
                                    "Одной зоне можно назначить разные действия для касания, удержания и скольжения.",
                                    "Assign separate actions to tap, hold and slide in the same area."))
                        if selected == .center && region.wrappedValue[.slide].command != .off
                            && region.wrappedValue[.outward].command != .off
                        {
                            Text(
                                tr(
                                    "Скольжение сработает раньше свайпа из центра. Отключите одно из назначений.",
                                    "Slide triggers before outward swipe. Disable one binding.")
                            ).foregroundStyle(.orange)
                        }
                        RuleEditor(
                            engine: engine, rule: rule, slide: trigger == .slide, center: selected == .center
                        )
                        .id("\(selected)-\(trigger)-\(profile.wrappedValue.id)")
                        if trigger == .slide {
                            scale(tr("Скорость", "Speed"), region.speed, 0.4...2)
                            DynamicsEditor(region: region)
                                .onChange(of: rule.wrappedValue.command) { _, cmd in
                                    if (!cmd.adjustable && !cmd.directional)
                                        || region.wrappedValue.perpendicular == cmd
                                    {
                                        region.wrappedValue.perpendicular = .off
                                    }
                                }
                            if rule.wrappedValue.command.adjustable {
                                pick(tr("Шаг", "Step"), region.precision)
                            }
                        }
                        if rule.wrappedValue.command == .favorites { Resources(entries: region.favorites) }
                        if rule.wrappedValue.command == .running && engine.prefs.appearance.windowMode == true {
                            Text(
                                tr(
                                    "Поперёк края — выбор окна. Для отмены нажмите Esc.",
                                    "Move across for windows. Press Esc to cancel.")
                            ).foregroundStyle(.secondary)
                        } else if rule.wrappedValue.command.selector {
                            Text(
                                tr(
                                    "Для отмены проведите к центру или нажмите Esc. Без клавиши выбор подтверждается при отрыве пальца.",
                                    "Swipe inward or press Esc to cancel. Without a key, lift to confirm.")
                            ).foregroundStyle(.primary.opacity(0.73)).fixedSize(
                                horizontal: false, vertical: true)
                        }
                    }.padding(20)
                }
                if rule.wrappedValue.command != .off {
                    Divider().padding(.horizontal, 18)
                    Button {
                        engine.demo(rule.wrappedValue, region.wrappedValue)
                    } label: {
                        Label(tr("Предпросмотр", "Preview"), systemImage: "eye").frame(maxWidth: .infinity)
                    }.controlSize(.large).glassButton().tint(look.accent).padding(.horizontal, 20).padding(
                        .vertical, 14)
                }
            }.frame(width: 378).clipShape(RoundedRectangle(cornerRadius: look.glass.curvature)).pane(look)
                .spotlight(tour == .action, look.accent, radius: look.glass.curvature)
        }
    }
    func devicePicker(_ label: String, _ binding: Binding<String>) -> some View {
        Picker(label, selection: binding) {
            Text(tr("Все", "All")).tag("")
            ForEach(engine.devices, id: \.self) { id in Text("Trackpad · " + id.suffix(6)).tag(id) }
            if !binding.wrappedValue.isEmpty && !engine.devices.contains(binding.wrappedValue) {
                Text("Offline · " + binding.wrappedValue.suffix(6)).tag(binding.wrappedValue)
            }
        }
    }
    var profilePage: some View {
        Form {
            Section(tr("Слои и контекст", "Layers and context")) {
                profiles
                TextField(tr("Название", "Name"), text: profile.name)
                Toggle(tr("Активен", "Active"), isOn: profile.enabled)
                pick(tr("Активация", "Activation"), profile.modifier)
                appField(tr("Приложение · пусто для всех", "App ID · empty for all"), profile.bundle)
                devicePicker(tr("Устройство профиля", "Profile device"), profile.device)
                if conflict {
                    Label(
                        tr(
                            "Уже есть профиль с теми же условиями. Работает первый.",
                            "Duplicate conditions. The first matching profile wins."),
                        systemImage: "exclamationmark.triangle"
                    ).foregroundStyle(.orange)
                }
                HStack {
                    pick(tr("Набор", "Preset"), $preset)
                    Button(tr("Создать", "Create")) {
                        var p = preset.make(engine.defaults)
                        p.modifier =
                            Modifier.allCases.first { key in
                                !engine.prefs.profiles.contains { $0.modifier == key }
                            } ?? .right_Command
                        engine.prefs.profiles.append(p)
                        profileID = p.id
                    }.disabled(engine.prefs.profiles.count >= Preferences.maxProfiles)
                    Button(tr("Удалить", "Delete"), role: .destructive) {
                        let id = profile.wrappedValue.id
                        profileID = nil
                        engine.prefs.profiles.removeAll { $0.id == id }
                    }.disabled(engine.prefs.profiles.count < 2)
                }
            }
            Catalog(engine: engine, selected: $profileID)
            Section(tr("Исключения", "Exceptions")) {
                appField(
                    tr("Отключить в приложениях", "Disable in apps"), $engine.prefs.excluded, multiple: true)
                Toggle(tr("Исключать игры", "Exclude games"), isOn: $engine.prefs.games)
                Toggle(
                    tr("Исключать полноэкранный режим", "Exclude full screen"), isOn: $engine.prefs.fullscreen)
            }
            Section(tr("Переключатель приложений", "App switcher")) {
                Toggle(
                    tr("Только видимый рабочий стол", "Current Space only"), isOn: $engine.prefs.currentSpace)
                Toggle(tr("Скрывать свёрнутые", "Hide minimized"), isOn: $engine.prefs.skipMinimized)
                appField(tr("Скрывать", "Hide"), $engine.prefs.hidden, multiple: true)
                appField(tr("Закрепить", "Pin"), $engine.prefs.pinned, multiple: true)
            }
        }
    }
    var conflict: Bool {
        let p = profile.wrappedValue
        return p.enabled
            && engine.prefs.profiles.contains {
                $0.enabled && $0.id != p.id && $0.modifier == p.modifier && $0.bundle == p.bundle
                    && $0.device == p.device
            }
    }
    func guardSection(_ title: String, _ binding: Binding<Protection>) -> some View {
        Section(title) {
            Toggle(tr("Отсекать крупные касания", "Reject large contacts"), isOn: binding.palm)
            scale(tr("Задержка после печати", "Typing delay"), binding.delay, 0...2, 0.01, " ms")
            scale(tr("Минимальный путь", "Minimum travel"), binding.minimum, 0.01...0.12)
            scale(tr("Допустимый угол", "Angle tolerance"), binding.angle, 10...75, 1, "°")
        }
    }
    var controls: some View {
        Form {
            Section {
                scale(
                    tr("Интервал двойного касания", "Double tap interval"), $engine.prefs.interval, 0.15...0.7,
                    0.01, " ms")
                devicePicker(tr("Принимать касания", "Accept input"), $engine.prefs.onlyDevice)
                pick(tr("Регулировка яркости", "Brightness target"), $engine.prefs.display)
            }
            guardSection(tr("С клавишей", "With modifier"), $engine.prefs.normal)
            guardSection(tr("Без клавиши", "Without modifier"), $engine.prefs.bare)
            Section(tr("Виброотклик", "Haptics")) {
                Toggle(tr("Включить", "Enable"), isOn: $engine.config.haptics)
                Picker(
                    tr("Характер отклика", "Pattern"),
                    selection: Binding(
                        get: { engine.prefs.appearance.pulse ?? 0 }, set: { engine.prefs.appearance.pulse = $0 }
                    )
                ) {
                    Text(tr("Привязка", "Alignment")).tag(0)
                    Text(tr("Лёгкий", "Generic")).tag(1)
                    Text(tr("Уровень", "Level change")).tag(2)
                }
                Toggle(tr("Начало", "Start"), isOn: $engine.prefs.feedback.start)
                Toggle(tr("Шаг", "Step"), isOn: $engine.prefs.feedback.step)
                Toggle(tr("Выбор", "Selection"), isOn: $engine.prefs.feedback.selection)
                Toggle(tr("Минимум и максимум", "Limits"), isOn: $engine.prefs.feedback.limit)
                Toggle(tr("Отмена", "Cancel"), isOn: $engine.prefs.feedback.cancel)
            }
        }
    }
    var appearance: some View {
        let look = $engine.prefs.appearance
        return Form {
            GlassControls(look: look)
            Section(tr("Цвет акцента", "Accent color")) {
                HStack {
                    ForEach([0.04, 0.12, 0.42, 0.55, 0.65, 0.77, 0.94], id: \.self) { hue in
                        Button {
                            look.hue.wrappedValue = hue
                        } label: {
                            Circle().fill(Color(hue: hue, saturation: 0.7, brightness: 1)).frame(
                                width: 24, height: 24)
                        }.buttonStyle(.plain).overlay {
                            if abs(look.hue.wrappedValue - hue) < 0.001 {
                                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                    Spacer()
                    Capsule().fill(Color(hue: look.hue.wrappedValue, saturation: 0.7, brightness: 1)).frame(
                        width: 170, height: 9)
                }
                Toggle(
                    tr("Выбор окна поперёк края", "Select window on second axis"),
                    isOn: Binding(
                        get: { look.windowMode.wrappedValue == true },
                        set: { look.windowMode.wrappedValue = $0 }))
                Toggle(
                    tr("Миниатюры окон", "Window previews"),
                    isOn: Binding(
                        get: { look.thumbnails.wrappedValue == true },
                        set: { value in
                            if value && !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
                            look.thumbnails.wrappedValue = value
                        }))
                if look.thumbnails.wrappedValue == true && !CGPreflightScreenCaptureAccess() {
                    Text(
                        tr(
                            "Разрешите запись экрана в настройках macOS и перезапустите приложение.",
                            "Allow Screen Recording in macOS and relaunch.")
                    ).foregroundStyle(.orange)
                }
            }
            Section(tr("Индикатор", "Indicator")) {
                pick(tr("Стиль", "Style"), look.style)
                pick(tr("Положение", "Position"), look.position)
                Button(tr("Показать индикатор", "Show indicator")) {
                    engine.demo(Rule(command: .volume), Region())
                }
            }
            Section(tr("Панели", "Panels")) {
                scale(tr("Иконки", "Icons"), look.size, 32...90, 1, " pt")
                scale(tr("Непрозрачность", "Opacity"), look.opacity, 0.35...1)
                scale(tr("Скругление", "Radius"), look.radius, 0...38, 1, " pt")
                scale(tr("Интервал", "Spacing"), look.gap, 0...24, 1, " pt")
                scale(tr("Цвет выделения", "Selection hue"), look.hue, 0...1)
                Toggle(tr("Показывать названия", "Show names"), isOn: look.names)
                Button(tr("Показать панель", "Show panel")) { engine.demo(Rule(command: .running), Region()) }
            }
        }
    }
    var system: some View {
        Form {
            Section {
                Picker("Language", selection: $language) {
                    Text("Русский").tag("ru")
                    Text("English").tag("en")
                }
                loginToggle
                #if RELEASE_UPDATES
                    updateToggle
                    Button(tr("Проверить обновления…", "Check for Updates…")) {
                        (NSApp.delegate as? Delegate)?.checkUpdates()
                    }
                #endif
                HStack {
                    Button(tr("Обучение", "Tutorial"), action: startTour)
                    Button(tr("Практика", "Practice")) {
                        preset = .standard
                        tutorial = true
                    }
                    .help(
                        tr(
                            "Проверить доступ и попробовать жест с правым ⌘",
                            "Check permissions and try a gesture with right ⌘"))
                    Spacer()
                    Text(tr("Пауза", "Pause"))
                    ForEach([5, 15, 30], id: \.self) { n in
                        Button("\(n) " + tr("мин", "min")) { engine.pause(n) }
                    }
                }
            }
            Section(tr("Диагностика", "Diagnostics")) {
                PerformanceView()
                if !engine.connected {
                    Text(
                        tr(
                            "Включите жесты или переподключите трекпад.",
                            "Enable input or reconnect your trackpad."))
                } else if !engine.filtering {
                    Text(
                        AXIsProcessTrusted()
                            ? tr(
                                "Фильтр не запустился. Переподключите устройство.",
                                "Filter unavailable. Reconnect device.")
                            : tr(
                                "Работает резервный возврат курсора. Для блокировки разрешите универсальный доступ.",
                                "Pointer fallback only. Allow Accessibility for filtering.")
                    ).foregroundStyle(.orange)
                }
                LabeledContent("Accessibility", value: AXIsProcessTrusted() ? "✓" : "—")
                LabeledContent(tr("Фильтр курсора", "Pointer filter"), value: engine.filtering ? "✓" : "—")
                LabeledContent(
                    tr("Трекпады", "Trackpads"), value: "\(engine.devices.count) · " + engine.device.suffix(6))
                LabeledContent(
                    tr("Аудиовыходы", "Audio outputs"),
                    value: AudioProperty.outputs().map { ($0.selected ? "✓ " : "") + $0.name }.joined(
                        separator: ", "))
                if conflict {
                    Text(
                        tr(
                            "Конфликт профилей. Проверьте условия активации.",
                            "Conflicting profiles. Check conditions.")
                    ).foregroundStyle(.orange)
                }
                Button(tr("Универсальный доступ…", "Accessibility…")) { engine.requestPermission() }
            }
            Section(tr("Настройки JSON", "JSON settings")) {
                SyncControl(engine: engine, sync: engine.sync)
                HStack {
                    Button(tr("Экспорт…", "Export…")) { export() }
                    Button(tr("Импорт…", "Import…")) { load() }
                    Button(tr("Сохранить в iCloud Drive…", "Save to iCloud Drive…")) { export(cloud: true) }
                    Button(tr("Из iCloud Drive…", "From iCloud Drive…")) { load(cloud: true) }
                }
                Text(
                    tr(
                        "Файл содержит пути, сайты и команды. Для переноса на другой Mac выберите тот же файл в iCloud Drive.",
                        "Includes paths, sites and actions. To transfer to another Mac, choose the same file in iCloud Drive."
                    )
                ).foregroundStyle(.secondary)
            }
        }
    }
    func cloudDirectory() throws -> URL {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Mobile Documents/com~apple~CloudDocs")
        guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }
        return url
    }
    func export(cloud: Bool = false) {
        do {
            let panel = NSSavePanel()
            if cloud { panel.directoryURL = try cloudDirectory() }
            panel.nameFieldStringValue = "Touchpad Pro.json"
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(engine.prefs)
            _ = try Preferences.checked(data)
            try data.write(to: url, options: .atomic)
        } catch { problem = error.localizedDescription }
    }
    func load(cloud: Bool = false) {
        do {
            let panel = NSOpenPanel()
            if cloud { panel.directoryURL = try cloudDirectory() }
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            incoming = try Preferences.checked(settingsData(at: url))
        } catch { problem = error.localizedDescription }
    }
}

struct SyncControl: View {
    @ObservedObject var engine: Engine
    @ObservedObject var sync: SettingsSync
    var body: some View {
        Toggle(
            tr("Автосохранение в iCloud Drive", "Auto-sync via iCloud Drive"),
            isOn: Binding(get: { sync.enabled }, set: { sync.configure($0, engine: engine) }))
        if sync.enabled && engine.reviewingImport {
            Text(tr("Автосохранение в iCloud приостановлено до завершения проверки. Проверьте действия и выключите «Тест».",
                    "iCloud auto-save is paused during review. Check bindings and turn off Test to resume."))
                .foregroundStyle(.secondary)
        }
        if sync.incoming != nil {
            Text(
                tr(
                    "В iCloud есть другая версия. Применяйте только доверенные команды. Текущие профили будут заменены, включится тест.",
                    "A different cloud version is available. Only accept trusted actions. Replaces local profiles and enables Test."
                ))
            HStack {
                Button(tr("Применить из iCloud", "Apply from iCloud")) { sync.accept(engine) }
                Button(tr("Отключить синхронизацию", "Stop sync")) { sync.configure(false, engine: engine) }
            }
        }
        if let issue = sync.issue { Text(issue).foregroundStyle(.orange) }
    }
}
