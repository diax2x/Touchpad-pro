import AppKit
import SwiftUI

private weak var currentEngine: Engine?
private func sample(_ count: Int32, _ id: Int32, _ x: Double, _ y: Double, _ device: UInt64, _ size: Double) {
    DispatchQueue.main.async {
        currentEngine?.input(count, id, Point(x: x, y: y), String(device), size)
    }
}

final class Engine: ObservableObject {
    @Published var config: Settings {
        didSet {
            if let data = try? JSONEncoder().encode(config) {
                UserDefaults.standard.set(data, forKey: "settings1")
            }
            if oldValue.enabled != config.enabled { reconnect() }
        }
    }
    @Published var point: Point?
    @Published var pressed = false
    @Published var connected = false
    @Published var filtering = false
    let sync = SettingsSync()
    @Published var prefs: Preferences {
        didSet {
            if let data = try? JSONEncoder().encode(prefs) {
                UserDefaults.standard.set(data, forKey: "profilesV1")
            }
            sync.changed(self)
            hud.look = prefs.appearance
            cancelAll()
        }
    }
    @Published var devices = [String]()
    @Published var device = ""
    // Persist only the review required by imports. A manual preview is temporary.
    private static let reviewKey = "pendingProfileReview"
    var reviewingImport: Bool { UserDefaults.standard.bool(forKey: Self.reviewKey) }
    func beginProfileReview() {
        UserDefaults.standard.set(true, forKey: Self.reviewKey)
        testing = true
    }
    @Published var testing = UserDefaults.standard.bool(forKey: Engine.reviewKey) {
        didSet {
            if !testing && reviewingImport {
                UserDefaults.standard.removeObject(forKey: Self.reviewKey)
                sync.resumeAfterReview(self)
            }
            report = ""
            cancelAll()
        }
    }
    @Published var report = ""
    @Published var paused: Date?
    @Published var live: Place?
    var recording = false { didSet { cancelAll() } }
    private var profile: Profile?
    private var overlay: Profile?
    private var dynamics = Dynamics()
    private var secondary = Dynamics()
    private var secondaryResidual = 0.0
    private var secondLevel: Level?
    private var undoLevels = [Command: Level]()
    private var radialOrigin: Point?
    private var visited = Set<UUID>()
    private var windowItems = [Item]()
    private var windowIndex = 0
    private var windowStart: Point?
    private var drawing = [Point]()
    @Published var liveField: UUID?
    @Published var activeName = ""
    @Published var calibrating = false {
        didSet {
            trace = []
            cancelAll()
        }
    }
    @Published var calibration = Calibration()
    private var trace = [Point]()
    func simulatePath(_ path: [Point], in profile: Profile) {
        guard let start = path.first else { return }
        let custom = profile.field(at: start)
        let active = custom.map { profile.overlay($0) } ?? profile
        var sample = Motion(start, 0, active, custom: custom != nil)
        let guardrails = active.modifier == .none ? prefs.bare : prefs.normal
        var result = tr("Нет жеста", "No gesture")
        if let a = sample.candidates.first {
            let zone = active[a]
            if path.count < 3 { result = zone[.tap].command.title }
            for (i, p) in path.enumerated() {
                if let (_, t, _) = sample.update(p, profile: active, protection: guardrails, time: Double(i) / 120)
                {
                    result = (custom?.name ?? a.title) + " · " + zone[t].command.title
                    break
                }
            }
        }
        if sample.candidates.isEmpty, let symbol = Drawing.match(path, in: profile.symbols) {
            result = symbol.name + " · " + symbol.rule.command.title
        }
        report = result
        hud.message(result)
    }
    private var appID = ""
    private var excluded = false
    private var motion: Motion?
    private var pending: DispatchWorkItem?
    private var previousTap: (UUID, Place, Double, String)?
    private var generation = 0
    private var lastEscape = escapeSerial()
    private var lastDeviceCheck = 0.0
    private var radial = false
    private var radialReady = false
    private var ignored = false
    private var pressureMonitor: Any?
    private var localPressure: Any?
    private var stopped = true
    let defaults: Settings
    @Published var seenTouch = false
    var preview = false
    let apps = Applications()
    private let hud = HUD()
    private var timer: Timer?
    private var pointerTimer: Timer?
    private var anchor: CGPoint?
    private var contact: Int32?
    private var blocked = false {
        didSet {
            if blocked {
                stopHolding()
                releasePointer()
            }
        }
    }
    private var level: Level?
    private var choices: [Item] = []
    private var index = 0
    private var lastTick = 0.0
    private var lastPlayerWrite = 0.0
    private var lastFrame = 0.0
    private var permissionCheck = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init() {
        var defaults = Settings()
        defaults[.bottom].apps = [
            "com.apple.Safari", "com.apple.finder", "com.apple.Notes", "org.telegram.desktop",
            "com.microsoft.VSCode",
        ].compactMap {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path
        }
        self.defaults = defaults
        let saved =
            UserDefaults.standard.data(forKey: "settings1").flatMap {
                try? JSONDecoder().decode(Settings.self, from: $0)
            } ?? defaults
        config = saved
        prefs =
            UserDefaults.standard.data(forKey: "profilesV1").flatMap {
                try? JSONDecoder().decode(Preferences.self, from: $0)
            } ?? Preferences(saved)
        hud.look = prefs.appearance
    }
    func start() {
        currentEngine = self
        onModifiers { flags in
            // Resolve the key immediately. Commit a selection outside the tap callback.
            if flags != 0 && currentEngine?.pressed == false {
                currentEngine?.syncKeys(observed: flags)
            } else {
                DispatchQueue.main.async { currentEngine?.syncKeys(observed: flags) }
            }
        }
        if sync.enabled { sync.configure(true, engine: self) }
        apps.record(NSWorkspace.shared.frontmostApplication)
        pressureMonitor = NSEvent.addGlobalMonitorForEvents(matching: .pressure) { [weak self] e in
            if e.stage == 2 { self?.force() }
        }
        localPressure = NSEvent.addLocalMonitorForEvents(matching: .pressure) { [weak self] e in
            if e.stage == 2 { self?.force() }
            return e
        }
        reconnect()
        context()
        schedulePolling()
    }
    private func schedulePolling() {
        let interval =
            !config.enabled || !connected || paused != nil ? 1.0 : filtering && !pressed ? 0.25 : 1.0 / 35
        if timer?.timeInterval == interval { return }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = interval * 0.15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func stop() {
        stopped = true
        timer?.invalidate()
        timer = nil
        cancelAll()
        disconnectTap()
        disconnectPad()
        connected = false
        activeName = ""
        filtering = false
        pressed = false
        contact = nil
        point = nil
        blocked = false
    }
    func reconnect() {
        stop()
        seenTouch = false
        stopped = false
        if config.enabled {
            connected = connectPad(sample)
            devices = (0..<8).map { padID(Int32($0)) }.filter { $0 != 0 }.map { String($0) }
            lastDeviceCheck = now
            checkTap()
        }
        schedulePolling()
    }
    func checkTap() {
        let previous = filtering
        if connected && AXIsProcessTrusted() {
            let active = connectTap()
            if filtering != active { filtering = active }
        } else if filtering {
            disconnectTap()
            filtering = false
        }
        if filtering != previous {
            if filtering && pressed && !blocked {
                if practicing { armPointer(Modifier.right_Command.bit) }
                else if !testing, let key = profile?.modifier { armPointer(key.bit) }
            }
            schedulePolling()
        }
    }
    func requestPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    private func refreshTitle() {
        let target = prefs.onlyDevice.isEmpty ? (device.isEmpty ? devices.first ?? "" : device) : prefs.onlyDevice
        let current =
            profile ?? prefs.resolve(appID, target, [.right_Command]) ?? prefs.resolve(appID, target, [.none])
            ?? prefs.resolve(appID, target, Set(Modifier.allCases))
        let title =
            !config.enabled || paused != nil || excluded || !connected
            ? "" : current.map { $0.name.isEmpty ? $0.modifier.title : $0.name } ?? ""
        if activeName != title { activeName = title }
    }
    func pause(_ minutes: Int) {
        paused = minutes == 0 ? nil : Date().addingTimeInterval(Double(minutes * 60))
        cancelAll()
        if timer != nil { schedulePolling() }
        refreshTitle()
    }
    private func poll() {
        guard !stopped else { return }
        if let end = paused, Date() >= end {
            paused = nil
            schedulePolling()
            refreshTitle()
        }
        guard config.enabled else { return }
        if now - lastDeviceCheck > 5 && contact == nil {
            lastDeviceCheck = now
            if !connected || padsChanged() {
                reconnect()
                return
            }
        }
        guard connected else { return }
        if now - permissionCheck > 2 {
            schedulePolling()
            refreshTitle()
            permissionCheck = now
            checkTap()
            context()
        }
        syncKeys()
    }
    func context() {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let id = app.bundleIdentifier ?? ""
        var skip = identifiers(prefs.excluded).contains(id)
        if prefs.games, let url = app.bundleURL,
            let category = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String,
            category == "public.app-category.games" || category.hasSuffix("-games")
        {
            skip = true
        }
        if prefs.fullscreen, let w = focusedWindow(), (attribute(w, "AXFullScreen") as Bool?) == true {
            skip = true
        }
        if id != appID || skip != excluded {
            appID = id
            excluded = skip
            // A sequence may open another app, but it must never resume after an exclusion.
            if skip { generation += 1 }
            cancelGesture()
            pending?.cancel()
            previousTap = nil
        }
    }
    private func cancelAll() {
        generation += 1
        pending?.cancel()
        previousTap = nil
        cancelGesture()
    }
    private func cancelGesture() {
        finish(false)
        profile = nil
        pressed = false
        blocked = false
        armPointer(0)
    }
    private func stopHolding() {
        pointerTimer?.invalidate()
        pointerTimer = nil
        anchor = nil
    }
    private func maintainPointer() {
        guard pressed, !blocked, let key = profile?.modifier, key != .none, activationFlags() & key.bit != 0 else {
            stopHolding()
            return
        }
        guard let position = CGEvent(source: nil)?.location else { return }
        if let anchor {
            if position != anchor { CGWarpMouseCursorPosition(anchor) }
        } else {
            anchor = position
            let timer = Timer(timeInterval: filtering ? 1.0 / 35 : 1.0 / 120, repeats: true) { [weak self] _ in
                self?.maintainPointer()
            }
            RunLoop.main.add(timer, forMode: .common)
            pointerTimer = timer
        }
    }
    // A separate input path keeps the walkthrough independent of user bindings.
    var practicing = false {
        didSet {
            cancelAll()
            practiceStart = nil
            practiceDone = false
        }
    }
    private var practiceStart: Double?
    @Published var practiceDone = false

    private func syncKeys(_ source: String? = nil, observed: Int32? = nil) {
        guard !recording, !calibrating, paused == nil, !excluded, !stopped, connected else { return }
        let previouslyPressed = pressed
        defer { if previouslyPressed != pressed && timer != nil { schedulePolling() } }
        let flags = observed ?? activationFlags()
        let serial = escapeSerial()
        let escape = (serial != lastEscape && (pressed || contact != nil || previousTap != nil))
            || CGEventSource.keyState(.combinedSessionState, key: 53)
        lastEscape = serial
        if practicing {
            let down = flags == Modifier.right_Command.bit && !escape
            if !down { practiceStart = nil }
            if pressed != down {
                pressed = down
                armPointer(down ? Modifier.right_Command.bit : 0)
            }
            return
        }
        if contact != nil && now - lastFrame > 0.65 {
            // A missing lift is a lost input stream, not confirmation of a selection.
            if profile?.modifier == Modifier.none { cancelGesture() } else { abort() }
        }
        let forceBound = motion?.candidates.first.map { profile?[$0][.force].command != Command.off } ?? false
        let click = NSEvent.pressedMouseButtons != 0
        let interruptedNow = interrupted()
        let cancel = escape || ((interruptedNow || click) && !(forceBound && click))
        if escape { generation += 1 }
        if cancel {
            pending?.cancel()
            previousTap = nil
        }
        if let active = profile {
            if cancel && !blocked { abort() }
            if active.modifier != .none && flags & active.modifier.bit == 0 {
                finish(!blocked && flags == 0)
                pressed = false
                profile = nil
                blocked = false
                armPointer(0)
            } else if active.modifier == .none && flags != 0 {
                cancelGesture()
            }
        }
        guard profile == nil, !cancel, flags != 0 || source != nil else { return }
        let target =
            source
            ?? (prefs.onlyDevice.isEmpty
                ? (devices.contains(device) ? device : devices.first ?? "") : prefs.onlyDevice)
        guard devices.contains(target), let active = prefs.resolve(appID, target, Modifier.held(flags)) else {
            return
        }
        if active.modifier != .none && NSEvent.pressedMouseButtons != 0 { return }
        profile = active
        refreshTitle()
        pressed = true
        blocked = false
        if active.modifier != .none && !testing {
            armPointer(active.modifier.bit)
            if observed == nil {
                maintainPointer()
            } else {
                DispatchQueue.main.async { [weak self] in self?.maintainPointer() }
            }
        }
    }
    private func lift() {
        contact = nil
        drawing = []
        overlay = nil
        liveField = nil
        radialOrigin = nil
        windowStart = nil
        dynamics = Dynamics()
        secondary = Dynamics()
        secondaryResidual = 0
        secondLevel = nil
        motion = nil
        level = nil
        ignored = false
        if point != nil { point = nil }
        if choices.isEmpty { live = nil }
    }
    private func finish(_ commit: Bool) {
        stopHolding()
        if !commit {
            for original in undoLevels.values {
                if !(original.undo?() ?? original.apply(Float(original.value))) { unavailable() }
            }
        }
        undoLevels.removeAll()
        let selected =
            commit && (!radial || radialReady) && choices.indices.contains(index)
            ? (windowItems.indices.contains(windowIndex) ? windowItems[windowIndex] : choices[index]) : nil
        visited.removeAll()
        windowItems = []
        if !choices.isEmpty || level != nil || secondLevel != nil { hud.hide() }
        choices = []
        radial = false
        radialReady = false
        index = 0
        lift()
        if !testing { selected?.launch { [weak self] in self?.unavailable() } }
    }
    private func abort() {
        blocked = true
        finish(false)
        tick(prefs.feedback.cancel)
    }
    private func force() {
        guard let a = motion?.candidates.first, let profile = overlay ?? profile,
            profile[a][.force].command != .off,
            motion?.fired == false
        else { return }
        blocked = false
        motion?.fired = true
        act(profile, a, .force, 0)
    }
    fileprivate func input(_ count: Int32, _ id: Int32, _ p: Point, _ source: String, _ size: Double) {
        guard connected, !stopped, paused == nil, !recording, !excluded,
            prefs.onlyDevice.isEmpty || prefs.onlyDevice == source
        else { return }
        if practicing {
            syncKeys()
            guard count == 1 else {
                point = nil
                practiceStart = nil
                return
            }
            point = p
            guard pressed, p.y <= 0.18 else {
                practiceStart = nil
                return
            }
            if let start = practiceStart {
                if abs(p.x - start) >= 0.18 && !practiceDone { practiceDone = true }
            } else { practiceStart = p.x }
            return
        }
        if source != device {
            guard contact == nil && choices.isEmpty && count > 0 else { return }
            device = source
            if let current = profile,
                current.id != prefs.resolve(appID, source, Modifier.held(activationFlags()))?.id
            {
                cancelGesture()
            }
        }
        if calibrating {
            if count == 1 && trace.count < 1024 {
                trace.append(p)
                point = p
            }
            if count == 0 {
                if trace.count > 4 { calibration.traces = Array((calibration.traces + [trace]).suffix(8)) }
                trace = []
                point = nil
            }
            return
        }
        syncKeys(count > 0 ? source : nil)
        lastFrame = now
        if count == 0 {
            if !blocked, !ignored, let base = profile, !drawing.isEmpty,
                let match = Drawing.match(drawing, in: base.symbols)
            {
                if testing {
                    report = match.name + " · " + match.rule.command.title
                } else if !run(match.rule, positive: true) {
                    unavailable()
                }
            }
            if let active = overlay ?? profile, let m = motion, !ignored, !blocked, !m.moved, !m.fired,
                now - m.time < 0.38,
                let a = m.candidates.first
            {
                tap(active, a)
            }
            if profile?.modifier == Modifier.none {
                finish(!blocked)
                profile = nil
                pressed = false
                blocked = false
            } else {
                lift()
            }
            return
        }
        if !seenTouch { seenTouch = true }
        if preview { point = p }
        guard let base = profile, !blocked else { return }
        if contact != id {
            let field = base.field(at: p)
            overlay = field.map { base.overlay($0) }
            liveField = field?.id
        }
        let active = overlay ?? base
        let protection = active.modifier == .none ? prefs.bare : prefs.normal
        if count > 2 || (protection.palm && size.isFinite && size > 2.8) {
            if active.modifier == .none {
                finish(false)
                ignored = true
            } else {
                abort()
            }
            return
        }
        if ignored { return }
        if contact != id {
            contact = id
            if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
                < protection.delay
            {
                ignored = true
                return
            }
            motion = Motion(p, now, active, custom: overlay != nil)
            drawing = []
            if motion?.candidates.isEmpty == true && !base.symbols.isEmpty && base.modifier != .none {
                drawing = [p]
            }
            level = nil
            if let area = motion?.candidates.first {
                tick(prefs.feedback.start)
                if area == .center && active[area][.slide].command == .radial && count == 1 {
                    // The wheel consumes this contact, including quick lifts and Test mode.
                    motion?.fired = true
                    act(active, area, .slide, 0)
                }
            }
        }
        if !drawing.isEmpty {
            if count != 1 {
                abort()
                return
            }
            if drawing.count < 1024 { drawing.append(p) }
            return
        }
        guard let first = motion?.candidates.first else { return }
        if count == 2 {
            if motion?.fired == false && active[first][.two_Fingers].command != .off {
                motion?.fired = true
                act(active, first, .two_Fingers, 0)
            } else if active[first][.two_Fingers].command == .off {
                if active.modifier == .none {
                    ignored = true
                    choices = []
                    hud.hide()
                } else {
                    abort()
                }
            }
            return
        }
        if radial, let start = radialOrigin ?? motion?.start, !choices.isEmpty {
            motion?.fired = true
            let previousReady = radialReady
            let previousIndex = index
            let previousOrigin = radialOrigin
            let dx = p.x - start.x
            let dy = p.y - start.y
            radialReady = hypot(dx, dy) > 0.055
            let n = choices.count
            let next = (Int((atan2(dx, dy) * Double(n) / (2 * .pi)).rounded()) + n) % n
            if next != index { tick(prefs.feedback.selection) }
            index = next
            if radialReady, let id = choices[index].submenu {
                radialReady = false
                if hypot(dx, dy) > 0.135 && !visited.contains(id) {
                    let child = panelItems(id.uuidString)
                    if !child.isEmpty {
                        visited.insert(id)
                        choices = child
                        index = 0
                        radialOrigin = p
                        tick(prefs.feedback.selection)
                    }
                }
            }
            if previousReady != radialReady || previousIndex != index || previousOrigin != radialOrigin {
                hud.wheel(choices, index, radialReady)
            }
            return
        }
        if !choices.isEmpty, let a = live, active[a][.slide].command == .running,
            prefs.appearance.windowMode == true, let app = choices[index].app,
            let start = windowStart ?? motion?.start
        {
            let across = a.edge?.vertical == true ? p.x - start.x : p.y - start.y
            if abs(across) > 0.075 {
                if windowItems.isEmpty {
                    windowItems = apps.switcher(prefs, windows: true, owner: app)
                    windowIndex = 0
                } else {
                    windowIndex = (windowIndex + (across > 0 ? 1 : -1) + windowItems.count) % windowItems.count
                }
                if !windowItems.isEmpty {
                    hud.selection(windowItems, windowIndex)
                    windowStart = p
                    return
                }
            }
        }
        if !choices.isEmpty || !undoLevels.isEmpty, let a = live, active[a].perpendicular == .off,
            !(prefs.appearance.windowMode == true && active[a][.slide].command == .running),
            motion?.cancelsSelection(p, from: a, profile: active) == true
        {
            abort()
            return
        }
        let last = motion?.last ?? p
        guard let (area, trigger, delta) = motion?.update(p, profile: active, protection: protection, time: now)
        else { return }
        let zone = active[area]
        let main = zone[.slide].command
        if trigger == .slide, zone.perpendicular != .off, zone.perpendicular != main,
            main.adjustable || main.directional
        {
            let cross = (motion?.vertical == true ? p.x - last.x : p.y - last.y) * zone.speed
            if abs(cross) > abs(delta) * 0.28 {
                secondaryAxis(zone.perpendicular, secondary.process(cross, at: now, zone: zone))
            }
            if abs(delta) < abs(cross) * 0.28 { return }
        }
        act(active, area, trigger, trigger == .slide ? dynamics.process(delta, at: now, zone: zone) : delta)
    }
    private func tap(_ profile: Profile, _ area: Place) {
        let single = profile[area][.tap].command
        let double = profile[area][.double_Tap].command
        guard double != .off else {
            if single != .off { act(profile, area, .tap, 0) }
            return
        }
        if let old = previousTap, old.0 == profile.id, old.1 == area, now - old.2 <= prefs.interval,
            old.3 == device
        {
            pending?.cancel()
            previousTap = nil
            act(profile, area, .double_Tap, 0)
        } else {
            previousTap = (profile.id, area, now, device)
            if single != .off {
                pending?.cancel()
                let serial = escapeSerial()
                let work = DispatchWorkItem { [weak self] in
                    guard let self, escapeSerial() == serial, !self.excluded, !self.stopped,
                        self.paused == nil, !CGEventSource.keyState(.combinedSessionState, key: 53)
                    else { return }
                    self.previousTap = nil
                    self.pending = nil
                    self.act(profile, area, .tap, 0)
                    if !self.pressed { self.finish(true) }
                }
                pending = work
                DispatchQueue.main.asyncAfter(deadline: .now() + prefs.interval, execute: work)
            }
        }
    }
    func levelFor(_ rule: Rule) -> Level? {
        switch rule.command {
        case .keyboard: return Level.keyboard()
        case .volume: return Level.open(.volume)
        case .brightness: return Level.display(prefs.display)
        case .player_Volume: return Player.volume(rule.target)
        default: return nil
        }
    }
    private func secondaryAxis(_ cmd: Command, _ delta: Double) {
        guard !testing else {
            report = cmd.title
            return
        }
        if cmd.directional {
            secondaryResidual += delta
            if abs(secondaryResidual) >= 0.085 {
                if !execute(Rule(command: cmd), positive: secondaryResidual > 0) { unavailable() }
                secondaryResidual.formTruncatingRemainder(dividingBy: 0.085)
            }
        } else if cmd.adjustable {
            if secondLevel == nil { secondLevel = levelFor(Rule(command: cmd)) }
            guard var value = secondLevel else {
                unavailable()
                return
            }
            let next = max(value.minimum, min(1, value.value + delta * 1.35))
            if next != value.value && value.apply(Float(next)) {
                if undoLevels[cmd] == nil { undoLevels[cmd] = value }
                value.value = next
                secondLevel = value
                hud.gauge(cmd, next)
                hud.hide(after: 1)
            }
        }
    }
    private func panelItems(_ id: String) -> [Item] {
        prefs.panels.first { $0.id.uuidString == id }?.entries.compactMap { resource -> Item? in
            if resource.path.hasPrefix("panel:"), let child = UUID(uuidString: String(resource.path.dropFirst(6))),
                let group = prefs.panels.first(where: { $0.id == child })
            {
                var item = Item(group.name, "folder.fill") { false }
                item.submenu = child
                return item
            }
            return Item(resource)
        } ?? []
    }
    private func list(_ rule: Rule, _ zone: Region) -> [Item] {
        switch rule.command {
        case .windows: return apps.switcher(prefs, windows: true)
        case .running: return apps.switcher(prefs)
        case .outputs: return AudioProperty.outputs()
        case .radial: return panelItems(rule.target)
        case .favorites: return zone.favorites.compactMap(Item.init)
        default: return prefs.panels.first { $0.id.uuidString == rule.target }?.entries.compactMap(Item.init) ?? []
        }
    }
    func demo(_ rule: Rule, _ zone: Region) {
        if rule.command.selector {
            let items = list(rule, zone)
            guard !items.isEmpty else {
                unavailable()
                return
            }
            if rule.command == .radial { hud.wheel(items, 0, true) } else { hud.selection(items, 0) }
        } else if rule.command.adjustable {
            hud.gauge(rule.command, 0.65)
        } else {
            hud.message(rule.command.title)
        }
        hud.hide(after: 1.6)
    }
    private func act(_ profile: Profile, _ a: Place, _ trigger: Trigger, _ delta: Double) {
        let zone = profile[a]
        let rule = zone[trigger]
        let command = rule.command
        guard command != .off else { return }
        let slide = trigger == .slide
        if testing {
            let text = [
                profile.modifier.title, overlay == nil ? a.title : profile.name, trigger.title, command.title,
            ].joined(separator: " · ")
            if text != report { report = text }
            live = a
            return
        }
        if live != a || (!slide && !choices.isEmpty) {
            if !choices.isEmpty { hud.hide() }
            choices = []
            windowItems = []
            windowStart = nil
            radialReady = false
            radialOrigin = nil
            index = 0
            level = nil
            live = a
            radial = false
        }
        if command.selector {
            let first = choices.isEmpty
            if first {
                choices = list(rule, zone)
                guard !choices.isEmpty else {
                    unavailable()
                    motion?.fired = true
                    return
                }
                if command == .outputs { index = choices.firstIndex { $0.selected } ?? 0 }
                radial = command == .radial && slide
                if radial {
                    if let id = UUID(uuidString: rule.target) { visited = [id] }
                    hud.wheel(choices, 0, false)
                    return
                }
            }
            let step = a.edge?.vertical == true ? 0.115 : 0.085
            let steps = Int(((motion?.quantize(delta, step: step) ?? 0) / step).rounded())
            if first || steps != 0 {
                let n = choices.count
                index = ((index + steps) % n + n) % n
                windowItems = []
                windowStart = motion?.last
                hud.selection(choices, index)
                tick(prefs.feedback.selection)
            }
            if !slide { motion?.fired = true }
            return
        }
        if command.adjustable && slide {
            if level == nil { level = levelFor(rule) }
            guard var value = level else {
                motion?.fired = true
                unavailable()
                return
            }
            let precision = command == .player_Volume ? max(0.01, zone.precision.step) : zone.precision.step
            let change = motion?.quantize(delta * (zone.precision == .fine ? 0.4 : 1.35), step: precision) ?? 0
            let next = min(1, max(value.minimum, value.value + change))
            if next == value.value && hud.isVisible { return }
            if next != value.value {
                if command == .player_Volume {
                    if now - lastPlayerWrite < 0.09 {
                        motion?.residual += change
                        return
                    }
                    lastPlayerWrite = now
                }
                guard value.apply(Float(next)) else {
                    motion?.fired = true
                    unavailable()
                    return
                }
                if undoLevels[command] == nil { undoLevels[command] = value }
                value.value = next
                level = value
                tick(next == 1 || next == value.minimum ? prefs.feedback.limit : prefs.feedback.step)
            }
            hud.gauge(command, next)
            hud.hide(after: 1.0)
            return
        }
        if command.directional && slide {
            guard abs(motion?.quantize(delta, step: command == .scroll ? 0.025 : 0.085) ?? 0) > 0 else { return }
        } else {
            motion?.fired = true
        }
        if !run(rule, positive: delta >= 0) {
            motion?.fired = true
            unavailable()
        }
    }
    private func run(_ rule: Rule, positive: Bool, nested: Bool = false) -> Bool {
        guard !testing else { return false }
        let cmd = rule.command
        if cmd.adjustable {
            guard let l = levelFor(rule) else { return false }
            return l.apply(Float(max(l.minimum, rule.amount)))
        }
        if cmd == .last_App {
            guard let item = apps.items(Settings()[.top]).dropFirst().first else { return false }
            item.launch { [weak self] in self?.unavailable() }
            return true
        }
        if cmd == .sequence {
            guard !nested, let group = prefs.macros.first(where: { $0.id.uuidString == rule.target }),
                !group.steps.isEmpty
            else { return false }
            generation += 1
            let token = generation
            let serial = escapeSerial()
            for (i, step) in group.steps.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.45) { [weak self] in
                    guard let self, self.generation == token else { return }
                    guard serial == escapeSerial(), !CGEventSource.keyState(.combinedSessionState, key: 53),
                        !self.excluded, !self.testing, !self.stopped, self.paused == nil
                    else {
                        self.generation += 1
                        return
                    }
                    if !self.run(step, positive: true, nested: true) {
                        self.generation += 1
                        self.unavailable()
                    }
                }
            }
            return true
        }
        if cmd == .now_Playing {
            guard let track = Player.track() else { return false }
            hud.message(track)
            return true
        }
        let success = execute(rule, positive: positive)
        if success && [.next_Track, .previous_Track, .play_Pause].contains(cmd) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                if let track = Player.track() { self?.hud.message(track) }
            }
        }
        return success
    }
    private func unavailable() {
        hud.message(
            tr(
                "Недоступно. Проверьте устройство, список и разрешения.",
                "Unavailable. Check device, list and permissions."))
    }
    private func tick(_ on: Bool) {
        if on && !testing && config.haptics && now - lastTick > 0.065 {
            lastTick = now
            NSHapticFeedbackManager.defaultPerformer.perform(
                prefs.appearance.pulse == 1 ? .generic : prefs.appearance.pulse == 2 ? .levelChange : .alignment,
                performanceTime: .now)
        }
    }
}
