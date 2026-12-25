import Foundation

// Only sync after explicit opt-in. Never apply remote hotkeys or macros silently.
final class SettingsSync: ObservableObject {
    @Published var enabled = UserDefaults.standard.bool(forKey: "cloudSync")
    @Published var incoming: Preferences?
    @Published var issue: String?
    private var timer: Timer?
    private var work: DispatchWorkItem?
    private var last: Data?
    private var dirty = false
    private var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Mobile Documents/com~apple~CloudDocs/Touchpad Pro Sync.json")
    }
    private func read() throws -> Data? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.deletingLastPathComponent().path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        guard fm.fileExists(atPath: file.path) else { return nil }
        let info = try file.resourceValues(forKeys: [
            .fileSizeKey, .isSymbolicLinkKey, .ubiquitousItemDownloadingStatusKey,
        ])
        guard info.isSymbolicLink != true, (info.fileSize ?? 0) <= 4_000_000 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if info.ubiquitousItemDownloadingStatus == .notDownloaded {
            try fm.startDownloadingUbiquitousItem(at: file)
            throw CocoaError(.fileReadUnknown)
        }
        return try Data(contentsOf: file)
    }
    func configure(_ on: Bool, engine: Engine) {
        timer?.invalidate()
        work?.cancel()
        issue = nil
        enabled = on
        UserDefaults.standard.set(on, forKey: "cloudSync")
        last = nil
        incoming = nil
        dirty = false
        guard on else { return }
        check(engine, initial: true)
        if enabled {
            timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self, weak engine] _ in
                if let engine { self?.check(engine) }
            }
        }
    }
    func changed(_ engine: Engine) {
        guard enabled else { return }
        dirty = true
        work?.cancel()
        let next = DispatchWorkItem { [weak self, weak engine] in
            if let engine { self?.check(engine) }
        }
        work = next
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: next)
    }
    func accept(_ engine: Engine) {
        guard let value = incoming else { return }
        engine.testing = true
        engine.prefs = value
        dirty = false
        incoming = nil
    }
    private func check(_ engine: Engine, initial: Bool = false) {
        guard enabled, incoming == nil else { return }
        do {
            let remote = try read()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            let data = try encoder.encode(engine.prefs)
            if let remote, remote != last, remote != data {
                incoming = try Preferences.checked(remote)
                last = remote
                return
            }
            if remote == nil && !initial { throw CocoaError(.fileNoSuchFile) }
            if (dirty || initial) && remote != data {
                _ = try Preferences.checked(data)
                try data.write(to: file, options: remote == nil ? [.withoutOverwriting] : [.atomic])
                last = data
            } else {
                last = remote
            }
            dirty = false
        } catch {
            configure(false, engine: engine)
            issue = error.localizedDescription
        }
    }
}
