import AppKit
import SwiftUI
import UniformTypeIdentifiers

func pick<T: Choice>(_ label: String, _ value: Binding<T>) -> some View {
    Picker(label, selection: value) {
        ForEach(Array(T.allCases), id: \.self) { Text($0.title).tag($0) }
    }
}
func scale(
    _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double = 0.01,
    _ unit: String = "%"
) -> some View {
    HStack {
        Text(title)
        Slider(value: value, in: range, step: step).controlSize(.small)
        Text("\(Int((value.wrappedValue*(unit=="%" ? 100 : unit==" ms" ? 1000 : 1)).rounded()))\(unit)")
            .monospacedDigit().foregroundStyle(.secondary).frame(width: 68, alignment: .trailing)
    }
}
func chooseFiles(apps: Bool = false, many: Bool = false) -> [URL] {
    let dialog = NSOpenPanel()
    dialog.allowsMultipleSelection = many
    dialog.canChooseDirectories = !apps
    if apps {
        dialog.allowedContentTypes = [.applicationBundle]
        dialog.directoryURL = URL(fileURLWithPath: "/Applications")
    }
    return dialog.runModal() == .OK ? dialog.urls : []
}
func appField(_ title: String, _ value: Binding<String>, multiple: Bool = false) -> some View {
    HStack {
        TextField(title, text: value, prompt: Text(title))
        Button {
            let ids = chooseFiles(apps: true, many: multiple).compactMap { Bundle(url: $0)?.bundleIdentifier }
            if !ids.isEmpty {
                value.wrappedValue = ((multiple ? identifiers(value.wrappedValue) : []) + ids).joined(
                    separator: ", ")
            }
        } label: {
            Image(systemName: "folder")
        }
    }
}
struct Recorder: View {
    @ObservedObject var engine: Engine
    @Binding var key: KeyCombo
    @State private var monitor: Any?
    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            engine.recording = false
        }
    }
    var body: some View {
        Button(
            monitor != nil
                ? tr("Нажмите клавиши · Esc для выхода", "Press keys · Esc to cancel")
                : key.label.isEmpty ? tr("Записать сочетание", "Record shortcut") : key.label
        ) {
            if monitor != nil {
                stop()
                return
            }
            engine.recording = true
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let flags = event.modifierFlags.intersection([.command, .control, .option, .shift, .function])
                if event.keyCode != 53 || !flags.isEmpty {
                    var label = ""
                    for (flag, text) in [
                        (NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
                        (.function, "fn "),
                    ] where flags.contains(flag) { label += text }
                    let name = event.charactersIgnoringModifiers?.uppercased() ?? ""
                    label +=
                        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "#\(event.keyCode)" : name
                    key = KeyCombo(code: event.keyCode, flags: UInt64(flags.rawValue), label: label)
                }
                stop()
                return nil
            }
        }.onDisappear { stop() }.onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
        ) { _ in stop() }
    }
}
struct Resources: View {
    @Binding var entries: [Resource]
    @State private var editing: UUID?
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Menu(tr("Добавить", "Add")) {
                Button(tr("Программы, файлы и папки…", "Apps, files and folders…")) {
                    entries += chooseFiles(many: true).map { Resource(path: $0.path) }
                }
                Button(tr("Сайт", "Website")) { add("https://") }
                Button(tr("Системные настройки", "System Settings")) { add("x-apple.systempreferences:") }
                Button(tr("Быстрая команда", "Shortcut")) { add("shortcuts://run-shortcut?name=") }
            }
            ForEach($entries) { $entry in
                let id = entry.id
                let pos = entries.firstIndex { $0.id == id } ?? 0
                HStack {
                    if let item = Item(entry) {
                        Image(nsImage: item.icon).resizable().frame(width: 24, height: 24)
                    }
                    Button(
                        Item(entry)?.name ?? (entry.path.hasPrefix("panel:") ? "↳ " + entry.name : entry.path)
                    ) { editing = editing == entry.id ? nil : entry.id }
                    .buttonStyle(.plain).lineLimit(1)
                    Spacer()
                    Button {
                        editing = editing == entry.id ? nil : entry.id
                    } label: {
                        Image(systemName: "pencil")
                    }
                    Button {
                        guard let current = entries.firstIndex(where: { $0.id == id }),
                            entries.indices.contains(current - 1)
                        else { return }
                        entries.swapAt(current, current - 1)
                    } label: {
                        Image(systemName: "chevron.up")
                    }.disabled(pos == 0)
                    Button {
                        guard let current = entries.firstIndex(where: { $0.id == id }),
                            entries.indices.contains(current + 1)
                        else { return }
                        entries.swapAt(current, current + 1)
                    } label: {
                        Image(systemName: "chevron.down")
                    }.disabled(pos + 1 >= entries.count)
                    Button {
                        entries.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                }.buttonStyle(.borderless)
                if editing == entry.id {
                    TextField(tr("Название", "Name"), text: $entry.name)
                    TextField("SF Symbol", text: $entry.icon)
                    TextField("URL / Path", text: $entry.path)
                }
            }
        }
    }
    func add(_ path: String) {
        let item = Resource(path: path)
        entries.append(item)
        editing = item.id
    }
}
struct RuleEditor: View {
    @ObservedObject var engine: Engine
    @Binding var rule: Rule
    var step = false
    var slide = false
    var center = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(
                tr("Действие", "Action"),
                selection: Binding(
                    get: { rule.command },
                    set: { value in
                        if rule.command != value { rule = Rule(command: value) }
                    })
            ) {
                ForEach(
                    Command.allCases.filter { cmd in
                        (!step || (!cmd.selector && cmd != .sequence)) && (cmd != .radial || (center && slide))
                    }, id: \.self
                ) { Text($0.title).tag($0) }
            }
            switch rule.command {
            case .shortcut: Recorder(engine: engine, key: $rule.key)
            case .open:
                HStack {
                    TextField("URL / Path", text: $rule.target)
                    Button("…") { if let url = chooseFiles().first { rule.target = url.path } }
                }
            case .sequence, .panel, .radial:
                Picker(tr("Список", "List"), selection: $rule.target) {
                    Text(tr("Выберите…", "Choose…")).tag("")
                    ForEach(rule.command == .sequence ? engine.prefs.macros : engine.prefs.panels) {
                        Text($0.name).tag($0.id.uuidString)
                    }
                }
                if rule.command == .sequence ? engine.prefs.macros.isEmpty : engine.prefs.panels.isEmpty {
                    Text(
                        rule.command == .sequence
                            ? tr(
                                "Создайте последовательность в разделе «Панели».",
                                "Create a sequence in Panels.")
                            : tr(
                                "Создайте панель и добавьте в неё приложения в разделе «Панели».",
                                "Create a panel and add apps in Panels.")
                    )
                    .font(.caption).foregroundStyle(.secondary)
                } else if rule.target.isEmpty {
                    Text(
                        tr(
                            "Выберите список выше, чтобы привязать его к жесту.",
                            "Select a list above to bind it to this gesture.")
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
            case .player_Volume:
                Picker(tr("Плеер", "Player"), selection: $rule.target) {
                    Text(tr("Запущенный", "Running")).tag("")
                    Text("Music").tag("com.apple.Music")
                    Text("Spotify").tag("com.spotify.client")
                }
            default: EmptyView()
            }
            if !slide && rule.command.adjustable { scale(tr("Уровень", "Level"), $rule.amount, 0...1) }
        }
    }
}
struct GroupEditor: View {
    @ObservedObject var engine: Engine
    @Binding var groups: [CollectionGroup]
    let macros: Bool
    var body: some View {
        Section(macros ? tr("Последовательности", "Sequences") : tr("Мои панели", "My panels")) {
            ForEach($groups) { $group in
                DisclosureGroup(group.name.isEmpty ? "…" : group.name) {
                    TextField(tr("Название", "Name"), text: $group.name)
                    if macros {
                        ForEach(group.steps.indices, id: \.self) { i in
                            HStack {
                                Text("\(i+1)")
                                RuleEditor(
                                    engine: engine,
                                    rule: Binding(
                                        get: { group.steps.indices.contains(i) ? group.steps[i] : Rule() },
                                        set: { if group.steps.indices.contains(i) { group.steps[i] = $0 } }),
                                    step: true)
                                Button {
                                    if group.steps.indices.contains(i) { group.steps.remove(at: i) }
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                            }
                        }
                        Button(tr("Добавить шаг", "Add step")) { group.steps.append(Rule(command: .open)) }
                            .disabled(group.steps.count >= Preferences.maxSteps)
                    } else {
                        Menu(tr("Вложенное круговое меню", "Add radial submenu")) {
                            ForEach(groups.filter { $0.id != group.id }) { child in
                                Button(child.name) {
                                    group.entries.append(
                                        Resource(name: child.name, path: "panel:" + child.id.uuidString))
                                }
                            }
                        }
                        Resources(entries: $group.entries)
                    }
                    Button(tr("Удалить список", "Delete list"), role: .destructive) {
                        groups.removeAll { $0.id == group.id }
                    }
                }
            }
            Button(
                macros
                    ? tr("+ Создать последовательность", "+ Create sequence")
                    : tr("+ Создать панель", "+ Create panel")
            ) {
                groups.append(CollectionGroup(name: tr("Список ", "List ") + String(groups.count + 1)))
            }
        }
    }
}
