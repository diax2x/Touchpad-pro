import AppKit
import AudioToolbox
import CoreAudio

private final class Backlight {
    typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    typealias SetValue = @convention(c) (UInt32, Float) -> Int32
    static let shared = Backlight()
    let get: Get?
    let set: SetValue?
    init() {
        let handle = dlopen(
            "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        get = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Get.self) }
        set = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map {
            unsafeBitCast($0, to: SetValue.self)
        }
    }
    func display() -> UInt32? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 && CGDisplayIsActive($0) != 0 }
    }
}

struct AudioProperty {
    let device: AudioDeviceID
    let selector: AudioObjectPropertySelector
    var scope = kAudioDevicePropertyScopeOutput
    var address: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    var writable: Bool {
        var a = address
        var flag = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(device, &a, &flag) == noErr && flag.boolValue
    }
    func read() -> UInt32? {
        var a = address
        var size: UInt32 = 4
        var bits: UInt32 = 0
        return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &bits) == noErr ? bits : nil
    }
    func write(_ bits: UInt32) -> Bool {
        var a = address
        var value = bits
        return AudioObjectSetPropertyData(device, &a, 0, nil, 4, &value) == noErr
    }
    static var output: UInt32? {
        AudioProperty(
            device: AudioObjectID(kAudioObjectSystemObject), selector: kAudioHardwarePropertyDefaultOutputDevice,
            scope: kAudioObjectPropertyScopeGlobal
        ).read()
    }
}

struct Level {
    var value: Double
    let minimum: Double
    var undo: (() -> Bool)? = nil
    let apply: (Float) -> Bool
    func adjusted(by delta: Double) -> Double {
        let next = min(1, max(minimum, value + delta))
        // Match the HUD at the lower end without trapping small upward movements.
        return delta < 0 && next < 0.005 ? minimum : next
    }
    static func open(_ action: Action) -> Level? {
        if action == .brightness {
            let b = Backlight.shared
            var value: Float = 0
            guard let id = b.display(), let set = b.set, b.get?(id, &value) == 0, (0...1).contains(value) else {
                return nil
            }
            return Level(value: Double(value), minimum: 0) { set(id, $0) == 0 }
        }
        guard action == .volume, let id = AudioProperty.output else { return nil }
        let mute = AudioProperty(device: id, selector: kAudioDevicePropertyMute)
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            let prop = AudioProperty(device: id, selector: selector)
            guard prop.writable, let bits = prop.read() else { continue }
            let v = Float(bitPattern: bits)
            guard (0...1).contains(v) else { continue }
            let initialMute = mute.read()
            let canMute = initialMute != nil && mute.writable
            return Level(
                value: initialMute == 1 ? 0 : Double(v), minimum: 0,
                undo: {
                    guard AudioProperty.output == id else { return false }
                    // Restore silence before restoring a nonzero gain on a muted device.
                    if canMute && initialMute == 1 && mute.read() != 1 && !mute.write(1) { return false }
                    guard prop.write(bits) else { return false }
                    guard canMute, let initialMute else { return true }
                    return mute.read() == initialMute || mute.write(initialMute)
                }
            ) { new in
                guard AudioProperty.output == id else { return false }
                if new == 0 {
                    let zeroed = prop.write(Float.zero.bitPattern)
                    if canMute && mute.write(1) { return true }
                    return zeroed
                }
                // Set gain before unmuting, including when reversing the same gesture.
                guard prop.write(new.bitPattern) else { return false }
                if mute.read() == 1 { return canMute && mute.write(0) }
                return true
            }
        }
        return nil
    }
}

struct Item {
    let url: URL
    var name: String
    var icon: NSImage
    var perform: (() -> Bool)?
    var selected = false
    var previewPID: pid_t?
    var submenu: UUID?
    var app: NSRunningApplication?

    init(_ url: URL, app: NSRunningApplication? = nil) {
        self.url = url
        self.app = app
        name =
            app?.localizedName
            ?? (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
        icon = app?.icon ?? NSWorkspace.shared.icon(forFile: url.path)
    }
    func launch(_ error: @escaping () -> Void) {
        if let perform {
            if !perform() { error() }
            return
        }
        if !url.isFileURL || url.pathExtension != "app" {
            if !NSWorkspace.shared.open(url) { error() }
            return
        }
        if let app {
            guard !app.isTerminated else {
                error()
                return
            }
            if app.isHidden { app.unhide() }
            if app.activate(options: []) { return }
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, failure in
            if failure != nil { DispatchQueue.main.async { error() } }
        }
    }
}

final class Applications {
    private var recent = [pid_t]()
    func record(_ app: NSRunningApplication?) {
        guard let app, app.activationPolicy == .regular else { return }
        recent.removeAll { $0 == app.processIdentifier }
        recent.insert(app.processIdentifier, at: 0)
        recent = Array(recent.prefix(100))
    }
    func items(_ zone: Zone) -> [Item] {
        if zone.action == .favorites {
            return zone.apps.filter { FileManager.default.fileExists(atPath: $0) }.map {
                Item(URL(fileURLWithPath: $0))
            }
        }
        let ws = NSWorkspace.shared
        record(ws.frontmostApplication)
        return ws.runningApplications.filter { $0.activationPolicy == .regular }
            .sorted {
                (recent.firstIndex(of: $0.processIdentifier) ?? 100)
                    < (recent.firstIndex(of: $1.processIdentifier) ?? 100)
            }
            .compactMap { app in app.bundleURL.map { Item($0, app: app) } }
    }
}

extension Item {
    init?(_ resource: Resource) {
        let path = resource.path
        let url: URL
        if path.hasPrefix("/") && FileManager.default.fileExists(atPath: path) {
            url = URL(fileURLWithPath: path)
        } else if let link = URL(string: path),
            ["https", "http", "x-apple.systempreferences", "shortcuts"].contains(link.scheme ?? "")
        {
            url = link
        } else {
            return nil
        }
        self.init(url)
        if !url.isFileURL {
            icon = NSImage(systemSymbolName: "globe", accessibilityDescription: nil) ?? icon
            name = url.host ?? path
        }
        if !resource.name.isEmpty { name = resource.name }
        if let custom = NSImage(systemSymbolName: resource.icon, accessibilityDescription: nil) { icon = custom }
    }
    init(_ title: String, _ symbol: String, run: @escaping () -> Bool) {
        self.init(URL(fileURLWithPath: "/"))
        name = title
        icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? icon
        perform = run
    }
}

extension AudioProperty {
    static func toggleMute(input: Bool) -> Bool {
        let key = input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice
        guard let id = AudioProperty(device: 1, selector: key, scope: kAudioObjectPropertyScopeGlobal).read()
        else { return false }
        let property = AudioProperty(
            device: id, selector: kAudioDevicePropertyMute,
            scope: input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput)
        guard property.writable, let value = property.read() else { return false }
        return property.write(value == 0 ? 1 : 0)
    }
    static func outputs() -> [Item] {
        var property = AudioProperty(
            device: 1, selector: kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal
        ).address
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(1, &property, 0, nil, &size) == 0, size > 0 else { return [] }
        var ids = [UInt32](repeating: 0, count: Int(size) / 4)
        guard AudioObjectGetPropertyData(1, &property, 0, nil, &size, &ids) == 0 else { return [] }
        let current = output
        return ids.compactMap { id -> Item? in
            var streams = AudioProperty(device: id, selector: kAudioDevicePropertyStreams).address
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &size) == 0, size > 0 else { return nil }
            var key = AudioProperty(
                device: id, selector: kAudioObjectPropertyName, scope: kAudioObjectPropertyScopeGlobal
            ).address
            var raw: Unmanaged<CFString>?
            size = UInt32(MemoryLayout.size(ofValue: raw))
            guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &raw) == 0,
                let title = raw?.takeRetainedValue()
            else { return nil }
            var item = Item(title as String, id == current ? "checkmark.circle.fill" : "speaker.wave.2") {
                AudioProperty(
                    device: 1, selector: kAudioHardwarePropertyDefaultOutputDevice,
                    scope: kAudioObjectPropertyScopeGlobal
                ).write(id)
            }
            item.selected = id == current
            return item
        }
    }
}

extension Level {
    static func display(_ target: DisplayTarget) -> Level? {
        if target == .built_In { return open(.brightness) }
        let b = Backlight.shared
        guard let set = b.set else { return nil }
        let ids = NSScreen.screens.compactMap { screen -> UInt32? in
            if target == .cursor && !screen.frame.contains(NSEvent.mouseLocation) { return nil }
            return screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
        }
        let pairs = ids.compactMap { id -> (UInt32, Float)? in
            var value: Float = 0
            guard b.get?(id, &value) == 0, (0...1).contains(value) else { return nil }
            return (id, value)
        }
        guard let first = pairs.first else { return nil }
        return Level(
            value: Double(first.1), minimum: 0, undo: { pairs.map { set($0.0, $0.1) }.allSatisfy { $0 == 0 } }
        ) { v in pairs.map { set($0.0, v) }.contains(0) }
    }
    static func keyboard() -> Level? {
        typealias Read = @convention(c) (AnyObject, Selector, UInt64) -> Float
        typealias Write = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
        let get = NSSelectorFromString("brightnessForKeyboard:")
        let set = NSSelectorFromString("setBrightness:forKeyboard:")
        guard keyboardLib != nil, let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type,
            let read = class_getInstanceMethod(cls, get), let write = class_getInstanceMethod(cls, set),
            let getType = method_getTypeEncoding(read), String(cString: getType) == "f24@0:8Q16",
            let setType = method_getTypeEncoding(write), String(cString: setType) == "B28@0:8f16Q20"
        else { return nil }
        let client = cls.init()
        let selector = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard client.responds(to: selector),
            let ids = client.perform(selector)?.takeRetainedValue() as? [NSNumber], let id = ids.first?.uint64Value
        else { return nil }
        let value = unsafeBitCast(method_getImplementation(read), to: Read.self)(client, get, id)
        guard (0...1).contains(value) else { return nil }
        return Level(value: Double(value), minimum: 0) { v in
            unsafeBitCast(method_getImplementation(write), to: Write.self)(client, set, v, id)
        }
    }
    private static let keyboardLib = dlopen(
        "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
}
