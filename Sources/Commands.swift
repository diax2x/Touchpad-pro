import AppKit
import CoreAudio

func identifiers(_ text: String) -> [String] {
    text.split { $0.isWhitespace || $0 == "," }.map(String.init)
}
func attribute<T>(_ object: AXUIElement, _ key: String) -> T? {
    // A stalled foreground app must not monopolize the input run loop.
    AXUIElementSetMessagingTimeout(object, 0.25)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(object, key as CFString, &value) == .success else { return nil }
    return value as? T
}
func focusedWindow() -> AXUIElement? {
    guard AXIsProcessTrusted(), let process = NSWorkspace.shared.frontmostApplication else { return nil }
    return attribute(AXUIElementCreateApplication(process.processIdentifier), "AXFocusedWindow")
}
func windowCommand(_ cmd: Command) -> Bool {
    guard let window = focusedWindow() else { return false }
    if cmd == .minimize {
        return AXUIElementSetAttributeValue(window, "AXMinimized" as CFString, kCFBooleanTrue) == .success
    }
    if cmd == .close_Window {
        guard let button: AXUIElement = attribute(window, "AXCloseButton") else { return false }
        return AXUIElementPerformAction(button, "AXPress" as CFString) == .success
    }
    if cmd == .full_Screen {
        let full: Bool = attribute(window, "AXFullScreen") ?? false
        return AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, !full as CFBoolean) == .success
    }
    var origin = CGPoint.zero
    guard let position: AXValue = attribute(window, "AXPosition"), AXValueGetValue(position, .cgPoint, &origin),
        let main = NSScreen.screens.first
    else { return false }
    let frames = NSScreen.screens.map { s -> CGRect in
        let f = s.visibleFrame
        return CGRect(x: f.minX, y: main.frame.height - f.maxY, width: f.width, height: f.height)
    }
    let i = frames.firstIndex { $0.insetBy(dx: -1, dy: -1).contains(origin) } ?? 0
    var rect = frames[i]
    if cmd == .next_Display {
        guard frames.count > 1 else { return false }
        rect = frames[(i + 1) % frames.count]
    }
    if cmd == .left_Half || cmd == .right_Half {
        rect.size.width /= 2
        if cmd == .right_Half { rect.origin.x += rect.width }
    }
    guard let point = AXValueCreate(.cgPoint, &rect.origin), let size = AXValueCreate(.cgSize, &rect.size) else {
        return false
    }
    _ = AXUIElementSetAttributeValue(window, "AXSize" as CFString, size)
    return AXUIElementSetAttributeValue(window, "AXPosition" as CFString, point) == .success
        && AXUIElementSetAttributeValue(window, "AXSize" as CFString, size) == .success
}
extension Applications {
    func switcher(_ prefs: Preferences, windows: Bool = false, owner: NSRunningApplication? = nil) -> [Item] {
        let ws = NSWorkspace.shared
        if windows {
            guard AXIsProcessTrusted(), let app = owner ?? ws.frontmostApplication,
                let list: [AXUIElement] = attribute(
                    AXUIElementCreateApplication(app.processIdentifier), "AXWindows")
            else { return [] }
            return list.map { window in
                let title: String = attribute(window, "AXTitle") ?? ""
                var item = Item(title.isEmpty ? app.localizedName ?? "Window" : title, "macwindow") {
                    _ = AXUIElementSetAttributeValue(window, "AXMinimized" as CFString, kCFBooleanFalse)
                    app.activate(options: [])
                    return AXUIElementPerformAction(window, "AXRaise" as CFString) == .success
                }
                item.previewPID = app.processIdentifier
                return item
            }
        }
        let hidden = identifiers(prefs.hidden)
        let pinned = identifiers(prefs.pinned)
        var visible = Set<Int32>()
        if prefs.currentSpace,
            let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]]
        {
            for w in info where w["kCGWindowLayer"] as? Int == 0 {
                if let pid = w["kCGWindowOwnerPID"] as? Int32 { visible.insert(pid) }
            }
        }
        var result = items(Settings()[.top]).filter { item in
            guard let app = item.app, !hidden.contains(app.bundleIdentifier ?? "") else { return false }
            if prefs.currentSpace && !visible.contains(app.processIdentifier) { return false }
            if prefs.skipMinimized && AXIsProcessTrusted() {
                if app.isHidden { return false }
                if let windows: [AXUIElement] = attribute(
                    AXUIElementCreateApplication(app.processIdentifier), "AXWindows"),
                    !windows.isEmpty && windows.allSatisfy({ (attribute($0, "AXMinimized") as Bool?) == true })
                {
                    return false
                }
            }
            return true
        }
        for id in pinned.reversed() where !hidden.contains(id) {
            if let i = result.firstIndex(where: { $0.app?.bundleIdentifier == id }) {
                let item = result.remove(at: i)
                result.insert(item, at: 0)
            } else if !prefs.currentSpace, !prefs.skipMinimized,
                let url = ws.urlForApplication(withBundleIdentifier: id)
            {
                result.insert(Item(url), at: 0)
            }
        }
        return result
    }
}

private func post(_ event: CGEvent) {
    event.setIntegerValueField(.eventSourceUserData, value: 0x5450_5052)
    event.post(tap: .cghidEventTap)
}
private func sendKey(_ key: UInt16, _ flags: CGEventFlags) -> Bool {
    guard AXIsProcessTrusted(), key < 128 else { return false }
    for down in [true, false] {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down) else { return false }
        event.flags = flags
        post(event)
    }
    return true
}
private func media(_ code: Int) -> Bool {
    guard AXIsProcessTrusted() else { return false }
    for down in [true, false] {
        guard
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: down ? 0xa00 : 0xb00),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: code << 16 | (down ? 0xa00 : 0xb00), data2: -1)?.cgEvent
        else { return false }
        if !down && [19, 20].contains(code) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { post(event) }
        } else {
            post(event)
        }
    }
    return true
}
private var keyboardMemory: Float = 0.6
func execute(_ rule: Rule, positive: Bool = true) -> Bool {
    switch rule.command {
    case .shortcut: return !rule.key.label.isEmpty && sendKey(rule.key.code, .init(rawValue: rule.key.flags))
    case .tabs: return sendKey(48, positive ? .maskControl : [.maskControl, .maskShift])
    case .next_Tab: return sendKey(48, .maskControl)
    case .previous_Tab: return sendKey(48, [.maskControl, .maskShift])
    case .new_Tab: return sendKey(17, .maskCommand)
    case .close_Tab: return sendKey(13, .maskCommand)
    case .reopen_Tab: return sendKey(17, [.maskCommand, .maskShift])
    case .left_Space: return sendKey(123, .maskControl)
    case .right_Space: return sendKey(124, .maskControl)
    case .spaces: return sendKey(positive ? 124 : 123, .maskControl)
    case .finder: return NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
    case .control_Center: return sendKey(8, .maskSecondaryFn)
    case .lock_Screen: return sendKey(12, [.maskControl, .maskCommand])
    case .mission_Control: return sendKey(126, .maskControl)
    case .app_Expose: return sendKey(125, .maskControl)
    case .desktop: return sendKey(103, .maskSecondaryFn)
    case .history: return sendKey(positive ? 30 : 33, .maskCommand)
    case .zoom: return sendKey(positive ? 24 : 27, .maskCommand)
    case .seek: return sendKey(positive ? 124 : 123, [])
    case .playback_Speed: return sendKey(positive ? 47 : 43, .maskShift)
    case .frames: return sendKey(positive ? 124 : 123, [])
    case .scroll:
        guard AXIsProcessTrusted(),
            let e = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: positive ? 90 : -90, wheel2: 0,
                wheel3: 0)
        else { return false }
        e.flags = []
        post(e)
        return true
    case .middle_Click:
        guard AXIsProcessTrusted(), let location = CGEvent(source: nil)?.location else { return false }
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            guard
                let e = CGEvent(
                    mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: .center)
            else { return false }
            e.flags = []
            post(e)
        }
        return true
    case .minimize, .maximize, .left_Half, .right_Half, .full_Screen, .next_Display, .close_Window:
        return windowCommand(rule.command)
    case .play_Pause: return media(16)
    case .next_Track: return media(17)
    case .previous_Track: return media(18)
    case .forward: return media(19)
    case .rewind: return media(20)
    case .mute: return AudioProperty.toggleMute(input: false)
    case .microphone: return AudioProperty.toggleMute(input: true)
    case .next_Output:
        let list = AudioProperty.outputs()
        guard list.count > 1, let i = list.firstIndex(where: { $0.selected }) else { return false }
        return list[(i + 1) % list.count].perform?() ?? false
    case .toggle_Keyboard:
        guard let light = Level.keyboard() else { return false }
        if light.value > 0 {
            keyboardMemory = Float(light.value)
            return light.apply(0)
        }
        return light.apply(keyboardMemory)
    case .open:
        guard let item = Item(Resource(path: rule.target)) else { return false }
        return NSWorkspace.shared.open(item.url)
    default: return false
    }
}

// Only fixed player identifiers and bounded integer values enter AppleScript.
enum Player {
    static let known = ["com.apple.Music", "com.spotify.client"]
    static func running(_ preferred: String) -> String? {
        let ids = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        return known.first { ids.contains($0) && (preferred.isEmpty || preferred == $0) }
    }
    private static func run(_ id: String, _ body: String) -> NSAppleEventDescriptor? {
        guard known.contains(id) else { return nil }
        let source = "with timeout of 2 seconds\ntell application id \"\(id)\" to \(body)\nend timeout"
        return NSAppleScript(source: source)?.executeAndReturnError(nil)
    }
    static func track() -> String? {
        for id in known where running(id) != nil {
            if let text = run(id, "get name of current track & \" — \" & artist of current track")?.stringValue {
                return text
            }
        }
        return nil
    }
    static func volume(_ preferred: String) -> Level? {
        guard let id = running(preferred), let number = run(id, "get sound volume")?.int32Value,
            (0...100).contains(number)
        else { return nil }
        return Level(value: Double(number) / 100, minimum: 0) { value in
            run(id, "set sound volume to \(Int((value*100).rounded()))") != nil
        }
    }
}
