import AppKit
import Combine
import ScreenCaptureKit
import SwiftUI

#if RELEASE_UPDATES
    import Sparkle
#endif

final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let engine = Engine()
    var profileObserver: AnyCancellable?
    #if RELEASE_UPDATES
        private var updater: SPUStandardUpdaterController?
    #endif
    #if RELEASE_UPDATES
        var checksUpdates: Bool {
            get { updater?.updater.automaticallyChecksForUpdates ?? false }
            set { updater?.updater.automaticallyChecksForUpdates = newValue }
        }
        func checkUpdates() { updater?.checkForUpdates(nil) }
    #endif
    var status: NSStatusItem!
    var window: NSWindow!
    var toggle: NSMenuItem!
    func applicationDidFinishLaunching(_ notification: Notification) {
        let diagnostic = CommandLine.arguments.contains("--check")
        if !diagnostic, let id = Bundle.main.bundleIdentifier,
            let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: {
                $0 != NSRunningApplication.current
            })
        {
            other.activate(options: [])
            NSApp.terminate(nil)
            return
        }
        if !diagnostic
            && (Bundle.main.bundleURL.path.hasPrefix("/Volumes/")
                || Bundle.main.bundleURL.path.contains("/AppTranslocation/"))
        {
            let alert = NSAlert()
            alert.messageText = tr("Установите Touchpad Pro", "Install Touchpad Pro")
            alert.informativeText = tr(
                "Перетащите приложение в «Программы» и откройте его оттуда, чтобы сохранить разрешения и получать обновления.",
                "Drag the app into Applications and open it there to keep permissions and receive updates.")
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image =
            NSImage(
                systemSymbolName: "rectangle.bottomthird.inset.filled", accessibilityDescription: "Touchpad Pro"
            )
            ?? NSImage(systemSymbolName: "command", accessibilityDescription: "Touchpad Pro")
        status.button?.toolTip = "Touchpad Pro"
        profileObserver = engine.$activeName.removeDuplicates().sink { [weak self] value in
            self?.status.button?.toolTip = "Touchpad Pro · " + value
            self?.status.button?.imagePosition = .imageLeading
            self?.status.button?.title = value.isEmpty ? "" : " " + String(value.prefix(14))
        }
        #if RELEASE_UPDATES
            if !diagnostic {
                updater = SPUStandardUpdaterController(
                    startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            }
        #endif
        rebuildMenu()
        NotificationCenter.default.addObserver(
            self, selector: #selector(rebuildMenu), name: .init("LocaleChanged"), object: nil)
        let host = NSHostingView(rootView: SettingsView(engine: engine))
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1150, height: 710),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        window.title = "Touchpad Pro"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.contentMinSize = NSSize(width: 960, height: 635)
        if !diagnostic { window.setFrameAutosaveName("GlassSettingsWindow") }
        window.contentView = host
        window.delegate = self
        window.isReleasedWhenClosed = false
        if diagnostic || !window.setFrameUsingName("GlassSettingsWindow") { window.center() }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self, selector: #selector(changed(_:)), name: NSWorkspace.didActivateApplicationNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        if diagnostic {
            print(
                "volume available:", Level.open(.volume) != nil, "brightness available:",
                Level.open(.brightness) != nil)
            print("keyboard:", Level.keyboard() != nil, "outputs:", AudioProperty.outputs().count)
            print("running:", engine.apps.items(engine.config[.top]).count, "AX:", AXIsProcessTrusted())
            engine.connected = connectPad { _, _, _, _, _, _ in }
            print("trackpad registered:", engine.connected)
            let trusted = AXIsProcessTrusted()
            let tapActive = trusted && connectTap()
            let warp = CGEvent(source: nil).map { CGWarpMouseCursorPosition($0.location).rawValue }
            let report = "pad=\(engine.connected) AX=\(trusted) tap=\(tapActive) warp=\(warp ?? -1)"
            print(report)
            disconnectTap()
            UserDefaults.standard.set(report, forKey: "lastInputCheck")
            if CommandLine.arguments.contains("--screens") {
                if CommandLine.arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
                if CommandLine.arguments.contains("--dark") {
                    NSApp.appearance = NSAppearance(named: .darkAqua)
                }
                if CommandLine.arguments.contains("--compact") {
                    window.setContentSize(NSSize(width: 965, height: 640))
                }
                show()
                Task { @MainActor in
                    defer {
                        disconnectPad()
                        NSApp.terminate(nil)
                    }
                    do {
                        for (i, page) in Page.allCases.enumerated() {
                            NotificationCenter.default.post(name: .init("CheckPage"), object: page)
                            try await Task.sleep(nanoseconds: 450_000_000)
                            let content = try await SCShareableContent.currentProcess
                            guard
                                let own = content.windows.first(where: {
                                    Int($0.windowID) == window.windowNumber
                                })
                            else {
                                print("No window")
                                return
                            }
                            let cfg = SCStreamConfiguration()
                            cfg.width = Int(own.frame.width) * 2
                            cfg.height = Int(own.frame.height) * 2
                            cfg.showsCursor = false
                            cfg.ignoreShadowsSingleWindow = true
                            let image = try await SCScreenshotManager.captureImage(
                                contentFilter: SCContentFilter(desktopIndependentWindow: own),
                                configuration: cfg)
                            let data = NSBitmapImageRep(cgImage: image).representation(
                                using: .png, properties: [:])
                            let folder = URL(
                                fileURLWithPath: FileManager.default.currentDirectoryPath + "/.build")
                            try data?.write(to: folder.appendingPathComponent("page-\(i).png"))
                            if i == 0 { try data?.write(to: folder.appendingPathComponent("preview.png")) }
                        }
                    } catch { print(error) }
                }
            } else {
                disconnectPad()
                NSApp.terminate(nil)
            }
            return
        }
        engine.start()
        if NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?
            .enumCodeValue != keyAELaunchedAsLogInItem
        {
            show()
        }
    }
    @objc func rebuildMenu() {
        let menu = NSMenu()
        menu.delegate = self
        toggle = menu.addItem(
            withTitle: tr("Включено", "Enabled"), action: #selector(toggleEnabled), keyEquivalent: "")
        menu.addItem(withTitle: tr("Настройки…", "Settings…"), action: #selector(show), keyEquivalent: ",")
        for minutes in [5, 15, 30, 0] {
            let item = menu.addItem(
                withTitle: minutes == 0
                    ? tr("Продолжить", "Resume")
                    : tr("Пауза на ", "Pause for ") + String(minutes) + tr(" мин", " min"),
                action: #selector(pause(_:)), keyEquivalent: "")
            item.tag = minutes
        }
        #if RELEASE_UPDATES
            let update = menu.addItem(
                withTitle: tr("Проверить обновления…", "Check for Updates…"),
                action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
            update.target = updater
        #endif
        menu.addItem(.separator())
        menu.addItem(
            withTitle: tr("Завершить Touchpad Pro", "Quit Touchpad Pro"),
            action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
    }
    @objc func pause(_ sender: NSMenuItem) { engine.pause(sender.tag) }
    func menuWillOpen(_ menu: NSMenu) { toggle.state = engine.config.enabled ? .on : .off }
    @objc func toggleEnabled() { engine.config.enabled.toggle() }
    @objc func show() {
        engine.preview = true
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func windowWillClose(_ notification: Notification) {
        engine.calibrating = false
        engine.preview = false
        engine.point = nil
    }
    @objc func changed(_ note: Notification) {
        engine.context()
        engine.apps.record(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }
    @objc func sleeping() { engine.stop() }
    @objc func wake() { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.engine.reconnect() } }
    func applicationWillTerminate(_ notification: Notification) { engine.stop() }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
